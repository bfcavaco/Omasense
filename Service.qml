import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons

// Omasense: a system monitor drawn on the desktop of every monitor.
//
// One collector process samples the machine; every screen's panel binds to
// the same sample and history here, so three monitors cost one collector.
Item {
  id: root
  visible: false

  property var shell: null
  property var manifest: null
  // Shown on the overview card; from the manifest the shell hands over,
  // else read from the plugin's own manifest.json.
  // The version of the code running, from this folder's own manifest: an
  // update runs from a release folder while the shell's manifest is still
  // the installed one.
  readonly property string version: fileVersion || (manifest && manifest.version ? String(manifest.version) : "")
  property string fileVersion: ""
  FileView {
    path: root.pluginDir + "/manifest.json"
    printErrors: false
    onLoaded: { try { root.fileVersion = String(JSON.parse(text()).version || "") } catch (e) {} }
  }

  readonly property string home: Quickshell.env("HOME")
  readonly property string pluginDir: String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/$/, "")
  readonly property string configDir: (Quickshell.env("XDG_CONFIG_HOME") || home + "/.config") + "/omasense"
  readonly property string settingsPath: configDir + "/settings.json"
  readonly property string themeColorsPath: home + "/.local/state/omarchy/current/theme/colors.toml"

  // ---------------------------------------------------------------- settings

  readonly property var intervals: [0.5, 1, 2, 5, 10]
  readonly property var defaults: ({ interval: 5, side: "right", ping: "1.1.1.1", screens: [], compact: false, animations: true, opacity: 0.78, blur: true, autostart: true, hidden: [], updates: true, procSort: "cpu", procSortDesc: false })
  property var settings: defaults
  readonly property real interval: {
    var v = Number(settings.interval)
    return intervals.indexOf(v) !== -1 ? v : 5
  }
  readonly property string side: settings.side === "left" ? "left" : "right"
  readonly property bool compact: !!settings.compact
  readonly property string pingHost: typeof settings.ping === "string" ? settings.ping : "1.1.1.1"
  readonly property bool animate: settings.animations !== false
  readonly property real cardOpacity: {
    var v = Number(settings.opacity)
    return isNaN(v) ? 0.78 : Math.max(0.2, Math.min(1, v))
  }
  readonly property bool blur: settings.blur !== false
  readonly property bool autostart: settings.autostart !== false
  readonly property bool checkUpdates: settings.updates !== false
  // The processes card's sort, kept across restarts: "cpu", "mem", "gpu" or
  // "name", and for names whether Z comes first.
  readonly property string procSort: ["cpu", "mem", "gpu", "name"].indexOf(settings.procSort) !== -1 ? settings.procSort : "cpu"
  readonly property bool procSortDesc: settings.procSortDesc === true
  readonly property var hiddenCards: Array.isArray(settings.hidden) ? settings.hidden : []
  function cardShown(key) { return hiddenCards.indexOf(key) === -1 }
  function toggleCard(key) {
    var next = hiddenCards.filter(function(k) { return k !== key })
    if (next.length === hiddenCards.length) next.push(key)
    updateSetting("hidden", next)
  }

  // Whether the panels are up. At shell start that is the autostart
  // setting; after that only show/hide/toggle (IPC or the panel) change it.
  property bool shown: false
  property bool startDecided: false
  // The window (all cards in tabs, process table). Opened from the
  // overview card or IPC; closing it the usual way sets this back.
  property bool windowOpen: false
  property string windowTab: "cpu"
  // The collector runs only while the panels or the window are up.
  readonly property bool sampling: shown || windowOpen
  onSamplingChanged: {
    if (sampling) {
      collector.running = true
    } else {
      restart.stop()
      collector.running = false
    }
  }
  function decideStart(auto) {
    if (startDecided) return
    startDecided = true
    shown = auto
  }

  function applySettingsText(text) {
    var parsed = null
    try { parsed = JSON.parse(text) } catch (e) { parsed = null }
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return
    var next = ({})
    for (var d in defaults) next[d] = defaults[d]
    for (var k in parsed) next[k] = parsed[k]
    if (JSON.stringify(next) !== JSON.stringify(settings)) settings = next
  }

  // persist false changes the live value only (a slider mid-drag); the
  // file is written when the value is committed.
  function updateSetting(key, value, persist) {
    var next = ({})
    for (var k in settings) next[k] = settings[k]
    next[key] = value
    settings = next
    if (persist !== false) settingsFile.setText(JSON.stringify(next, null, 2) + "\n")
  }

  // omarchy-shell bfcavaco.omasense show | hide | toggle | openWindow | closeWindow | toggleWindow
  //   | openTab <tab> | checkUpdate | update | updateStatus | snapshot | snapshotInMemory
  ShellIpc {
    target: "bfcavaco.omasense"
    function show() { root.shown = true }
    function hide() { root.shown = false }
    function toggle() { root.shown = !root.shown }
    // A picture of each screen's cards, for a desktop overview to draw
    // (see snapshot() below). snapshot saves them as PNG files, which holds
    // up the whole shell for a moment; snapshotInMemory keeps them in memory,
    // named by image URLs for an Image in this shell: no wait, nothing saved.
    function snapshot(): void { root.snapshot(true) }
    function snapshotInMemory(): void { root.snapshot(false) }
    function openWindow() { root.windowOpen = true }
    function closeWindow() { root.windowOpen = false }
    function toggleWindow() { root.windowOpen = !root.windowOpen }
    // The settings in the overview card, on every screen.
    function toggleSettings(): void {
      var list = panels.instances || []
      for (var i = 0; i < list.length; i++) list[i].settingsOpen = !list[i].settingsOpen
    }
    // cpu, gpu, memory, network, storage, sensors, processes or services
    function openTab(tab: string) { root.windowTab = tab; root.windowOpen = true }
    function checkUpdate() { root.checkForUpdate() }
    function update() { root.applyUpdate() }
    // Load the running version's files again, in place (only with the
    // current entry point; no plugin folder is touched).
    function reload(): void { if (root.host && typeof root.host.reload === "function") root.host.reload() }
    // "available 2", "idle 0", ...
    function updateStatus(): string { return root.updateState + " " + root.updateCount }
  }

  // --------------------------------------------------------------- updates
  //
  // Installed with `omarchy plugin add`, the plugin folder is a git clone.
  // Every few hours it asks GitHub for the latest commit; when that commit
  // is ahead of the installed one, the overview card offers an update,
  // which `omarchy plugin update` applies (fast-forward only, validated,
  // rolled back on failure, plugins reloaded).

  readonly property string pluginId: "bfcavaco.omasense"
  // "idle", "checking", "available", "updating" or "failed".
  property string updateState: "idle"
  property int updateCount: 0

  // The installed plugin's git checkout, and where releases are kept. Set
  // by Omasense.qml; an older entry point leaves them to these defaults.
  property var host: null
  readonly property string repoDir: host && host.pluginDir ? host.pluginDir : pluginDir
  readonly property string dataDir: host && host.dataDir ? host.dataDir
    : (Quickshell.env("XDG_DATA_HOME") || home + "/.local/share") + "/omasense"
  // Updates never touch the plugin folder: the shell reloads every plugin
  // when a file there changes, and the wallpaper and bar go blank while
  // they do. A new version is taken from the checkout's own git objects
  // into releases/<commit> under dataDir instead, and Omasense.qml loads
  // it in place. The running version is releases' "current" when that is
  // ahead of the checkout, else the checkout itself.
  readonly property string updateCommon: [
    "dir=$1; data=$2",
    "[ -d \"$dir/.git\" ] || exit 3",
    "export GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND='ssh -oBatchMode=yes'",
    "base=$(git -C \"$dir\" rev-parse HEAD) || exit 2",
    "cur=$(cat \"$data/current\" 2>/dev/null || true)",
    "if [ -n \"$cur\" ] && [ -f \"$data/releases/$cur/Service.qml\" ] && git -C \"$dir\" merge-base --is-ancestor HEAD \"$cur\" 2>/dev/null; then base=$cur; fi",
    "timeout 60 git -C \"$dir\" fetch --quiet origin HEAD || exit 2",
    "new=$(git -C \"$dir\" rev-parse FETCH_HEAD) || exit 2"
  ].join("\n")
  readonly property string updateCheckScript: [
    updateCommon,
    "[ \"$base\" = \"$new\" ] && { echo 0; exit 0; }",
    // A local checkout ahead of GitHub (unpushed work) is not an update.
    "git -C \"$dir\" merge-base --is-ancestor \"$base\" \"$new\" || { echo 0; exit 0; }",
    "git -C \"$dir\" rev-list --count \"$base..$new\""
  ].join("\n")
  readonly property string updateApplyScript: [
    "set -e",
    updateCommon,
    "[ \"$base\" != \"$new\" ]",
    "git -C \"$dir\" merge-base --is-ancestor \"$base\" \"$new\"",
    "mkdir -p \"$data/releases\"",
    "tmp=\"$data/releases/.$new.tmp\"; rm -rf \"$tmp\"; mkdir -p \"$tmp\"",
    "git -C \"$dir\" archive \"$new\" | tar -x -C \"$tmp\"",
    "omarchy plugin validate \"$tmp\" >/dev/null",
    "[ -f \"$tmp/Service.qml\" ]",
    "rm -rf \"$data/releases/$new\"; mv \"$tmp\" \"$data/releases/$new\"",
    "printf '%s\\n' \"$new\" > \"$data/current.tmp\"; mv \"$data/current.tmp\" \"$data/current\"",
    // Keep the new release and the one running now; older ones go.
    "for d in \"$data/releases\"/*; do b=${d##*/}; [ \"$b\" = \"$new\" ] || [ \"$b\" = \"$base\" ] || rm -rf \"$d\"; done"
  ].join("\n")

  function checkForUpdate() {
    if (updateState === "updating" || updateCheck.running) return
    updateCheck.running = true
  }

  function applyUpdate() {
    if (updateState === "updating" || updater.running) return
    updateState = "updating"
    updater.running = true
  }

  Process {
    id: updateCheck
    command: ["bash", "-c", root.updateCheckScript, "omasense-update-check", root.repoDir, root.dataDir]
    stdout: StdioCollector {
      onStreamFinished: {
        var n = parseInt(text.trim(), 10)
        if (isNaN(n)) return
        root.updateCount = n
        if (root.updateState !== "updating") root.updateState = n > 0 ? "available" : "idle"
      }
    }
  }

  Process {
    id: updater
    // With an older entry point that cannot reload Omasense, the shell's
    // own plugin update (which reloads every plugin) is the way.
    command: root.host && typeof root.host.reload === "function"
      ? ["bash", "-c", root.updateApplyScript, "omasense-update", root.repoDir, root.dataDir]
      : ["omarchy-plugin-update", root.pluginId, "--yes"]
    stderr: StdioCollector {
      onStreamFinished: if (text.length) console.warn("omasense update:", text.slice(0, 2000))
    }
    // On success Omasense.qml loads the new release in place of this one;
    // nothing else in the shell reloads. An error means it did not go
    // through (network, not a fast-forward, validation).
    onExited: (code, status) => {
      if (code === 0) {
        root.updateState = "idle"
        root.updateCount = 0
        if (root.host && typeof root.host.reload === "function") Qt.callLater(root.host.reload)
      } else {
        root.updateState = "failed"
      }
    }
  }

  // First look shortly after start, then every six hours.
  Timer {
    interval: 45 * 1000
    running: root.checkUpdates
    onTriggered: root.checkForUpdate()
  }
  Timer {
    interval: 6 * 60 * 60 * 1000
    running: root.checkUpdates
    repeat: true
    onTriggered: root.checkForUpdate()
  }

  function showOn(name) {
    var list = settings.screens
    if (!Array.isArray(list) || list.length === 0) return true
    return list.indexOf(name) !== -1
  }
  // Show or hide the cards on one monitor. Every monitor on is stored as
  // [] (so a monitor plugged in later shows them too), and the last
  // monitor showing them stays on: its settings are the way back.
  function toggleScreen(name) {
    var all = Quickshell.screens.map(function(s) { return s.name })
    var list = settings.screens
    var next = Array.isArray(list) && list.length ? list.slice() : all.slice()
    var i = next.indexOf(name)
    if (i !== -1) next.splice(i, 1)
    else next.push(name)
    if (!all.some(function(n) { return next.indexOf(n) !== -1 })) return
    updateSetting("screens", all.every(function(n) { return next.indexOf(n) !== -1 }) ? [] : next)
  }

  Component.onCompleted: Quickshell.execDetached(["mkdir", "-p", root.configDir])

  FileView {
    id: settingsFile
    path: root.settingsPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.applySettingsText(text())
      root.decideStart(root.autostart)
    }
    // No settings file yet: the defaults, which start shown.
    onLoadFailed: root.decideStart(true)
  }

  // ------------------------------------------------------------------ theme

  // The Omarchy palette, read straight from the current theme so the charts
  // can use its greens, blues and reds as well as the shell's accent.
  property var themeColors: ({})

  FileView {
    path: root.themeColorsPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var out = ({})
      var lines = text().split("\n")
      for (var i = 0; i < lines.length; i++) {
        var m = lines[i].match(/^\s*([a-z_]+)\s*=\s*"(#[0-9a-fA-F]{6,8})"/)
        if (m) out[m[1]] = m[2]
      }
      root.themeColors = out
    }
  }

  function themeColor(key, fallback) {
    var v = themeColors[key]
    return v ? v : fallback
  }

  readonly property var pal: ({
    text: Commons.Color.foreground,
    bright: themeColor("bright_foreground", Commons.Color.foreground),
    muted: Util.alpha(Commons.Color.foreground, 0.55),
    faint: Util.alpha(Commons.Color.foreground, 0.08),
    background: Commons.Color.background,
    accent: Commons.Color.accent,
    card: Util.alpha(Commons.Color.background, cardOpacity),
    motion: animate,
    cardBorder: Util.alpha(Commons.Color.foreground, 0.09),
    radius: Math.max(16, Style.cornerRadius),
    ok: themeColor("green", "#9ece6a"),
    warn: Commons.Color.warning,
    bad: Commons.Color.urgent,
    blue: themeColor("blue", "#7aa2f7"),
    cyan: themeColor("cyan", "#449dab"),
    magenta: themeColor("magenta", "#ad8ee6"),
    yellow: themeColor("yellow", "#e0af68"),
    orange: themeColor("orange", "#eb927b"),
    green: themeColor("green", "#9ece6a"),
    red: themeColor("red", "#f7768e")
  })

  // ---------------------------------------------------------------- samples

  readonly property int capacity: 61
  property var sample: null
  property int revision: 0
  property var history: ({ cpu: [], cores: [], gpu: [], mem: [], swap: [], rx: [], tx: [], read: [], write: [] })

  function push(list, v) {
    var out = list.slice(Math.max(0, list.length - capacity))
    out.push(Number(v) || 0)
    return out
  }

  function ingest(line) {
    var s
    try { s = JSON.parse(line) } catch (e) { return }
    if (!s || typeof s !== "object" || !s.cpu) return
    var h = history
    var memPct = s.mem && s.mem.total ? s.mem.used / s.mem.total * 100 : 0
    var swapPct = s.mem && s.mem.swapTotal ? s.mem.swapUsed / s.mem.swapTotal * 100 : 0
    history = {
      cpu: push(h.cpu, s.cpu.total),
      // One history per core, for the window's per-core list.
      cores: (s.cpu.cores || []).map(function(v, i) { return push((h.cores || [])[i] || [], v) }),
      gpu: push(h.gpu, s.gpu && s.gpu.util !== null ? s.gpu.util : 0),
      mem: push(h.mem, memPct),
      swap: push(h.swap || [], swapPct),
      rx: push(h.rx, s.net ? s.net.rx : 0),
      tx: push(h.tx, s.net ? s.net.tx : 0),
      read: push(h.read, s.io ? s.io.read : 0),
      write: push(h.write, s.io ? s.io.write : 0)
    }
    sample = s
    revision += 1
  }

  Process {
    id: collector
    command: ["python3", "-I", root.pluginDir + "/collector.py", String(root.interval), root.pingHost || "off"]
    running: false
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: data => root.ingest(data)
    }
    stderr: StdioCollector {
      onStreamFinished: if (text.length) console.warn("omasense collector:", text.slice(0, 2000))
    }
    // Keep sampling: a collector that dies is started again after a pause;
    // one stopped for a new cadence starts again straight away.
    onExited: (code, status) => {
      if (!root.sampling) return
      restart.interval = root.quickRestart ? 30 : 2000
      root.quickRestart = false
      restart.restart()
    }
  }

  property bool quickRestart: false

  Timer {
    id: restart
    onTriggered: collector.running = root.sampling
  }

  // A new cadence or ping host means a new collector.
  onIntervalChanged: restartCollector()
  onPingHostChanged: restartCollector()
  function restartCollector() {
    if (!collector.running) return
    quickRestart = true
    collector.running = false
  }

  // Panels size themselves to the height a bar leaves free; Hyprland's
  // monitor records carry that reserved area. Refresh them every few
  // seconds, as a bar that is shown or hidden does not announce itself: the
  // Omarchy bar reserves its height for a moment at startup, before it reads
  // its auto-hide setting, and a slow refresh would leave the panel that
  // much short until the next one.
  Timer {
    interval: 3000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: { Hyprland.refreshMonitors(); Hyprland.refreshToplevels() }
  }

  // An entry in the app launcher, so the cards closed from their button
  // come back the way any app opens: "Omasense" shows them, and its
  // actions open the window or hide the cards. Written (or rewritten, when
  // it changes) at every start into the user's applications and icons.
  readonly property string launcherScript: [
    "set -e",
    "src=$1; d=${XDG_DATA_HOME:-$HOME/.local/share}",
    "icon=$d/icons/hicolor/scalable/apps/omasense.svg",
    "mkdir -p \"${icon%/*}\" \"$d/applications\"",
    "cmp -s \"$src/assets/omasense.svg\" \"$icon\" || cp \"$src/assets/omasense.svg\" \"$icon\"",
    "sh=$(command -v omarchy-shell || echo /usr/share/omarchy/bin/omarchy-shell)",
    "ipc=\"$sh bfcavaco.omasense\"",
    "tmp=$(mktemp)",
    "printf '%s\\n' '[Desktop Entry]' 'Type=Application' 'Name=Omasense' 'GenericName=System Monitor'" +
      " 'GenericName[pt]=Monitor do sistema' 'Comment=Show the system monitor on the desktop'" +
      " 'Comment[pt]=Mostra o monitor do sistema no ambiente de trabalho'" +
      " \"Exec=$ipc show\" \"Icon=$icon\" 'Categories=System;Monitor;' 'Keywords=cpu;gpu;memory;monitor;sensors;'" +
      " 'Actions=window;hide;' '' '[Desktop Action window]' 'Name=Open window' 'Name[pt]=Abrir janela'" +
      " \"Exec=$ipc openWindow\" '' '[Desktop Action hide]' 'Name=Hide cards' 'Name[pt]=Esconder cartões'" +
      " \"Exec=$ipc hide\" > \"$tmp\"",
    "if cmp -s \"$tmp\" \"$d/applications/omasense.desktop\"; then rm -f \"$tmp\"; else chmod 644 \"$tmp\"; mv \"$tmp\" \"$d/applications/omasense.desktop\"; fi"
  ].join("\n")
  Process {
    running: true
    command: ["bash", "-c", root.launcherScript, "omasense-launcher",
      decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/$/, ""))]
  }

  // The panels stop moving where nobody sees them (DesktopPanel, "nobody
  // looking"). For that they need where the windows are, refreshed when
  // one opens, closes or moves (a resize says nothing; the refresh above
  // catches it), and whether the Omaspaces overview is open: its layers
  // ("bfcavaco-omaspaces", one per monitor, or the one the native overview
  // announces) open and close as it does.
  property int overviewLayers: 0
  readonly property bool overviewOpen: overviewLayers > 0
  readonly property var windowEvents: ["openwindow", "closewindow", "movewindowv2", "changefloatingmode",
    "fullscreen", "workspacev2", "activewindowv2", "togglegroup", "moveintogroup", "moveoutofgroup", "pin", "minimized"]
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "openlayer" || event.name === "closelayer") {
        if (String(event.data).trim() !== "bfcavaco-omaspaces") return
        if (event.name === "openlayer") root.overviewLayers++
        else root.overviewLayers = Math.max(0, root.overviewLayers - 1)
      } else if (event.name === "omaspaces") {
        if (String(event.data).trim() === "closed") root.overviewLayers = 0
      } else if (root.windowEvents.indexOf(event.name) !== -1) {
        windowRefresh.restart()
      }
    }
  }
  Timer {
    id: windowRefresh
    interval: 60
    onTriggered: Hyprland.refreshToplevels()
  }
  // A close that never arrived leaves the cards still for ten minutes at most.
  Timer {
    interval: 10 * 60 * 1000
    running: root.overviewOpen
    onTriggered: root.overviewLayers = 0
  }

  // ------------------------------------------------------------------ window

  LazyLoader {
    active: root.windowOpen
    SystemWindow {
      omasense: root
      visible: true
    }
  }

  // ---------------------------------------------------------------- snapshot
  //
  // Another plugin cannot reach this one's windows, and a compositor capture
  // takes a whole screen, not one layer. So a desktop overview (Omaspaces)
  // asks for a picture: each screen's cards are saved as a PNG in
  // $XDG_RUNTIME_DIR/omasense (toFiles), or kept in memory under an image
  // URL that an Image in this shell loads at once, and snapshot.json is
  // written last, naming them with where they sit on their screen (logical
  // pixels): { stamp, shown, panels: { "<screen>": { file | url, x, y, w, h } } }.
  readonly property string snapshotDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/omasense"
  property int snapshotSerial: 0
  Process {
    running: true
    command: ["mkdir", "-p", root.snapshotDir]
  }
  FileView {
    id: snapshotFile
    path: root.snapshotDir + "/snapshot.json"
    atomicWrites: true
    printErrors: false
  }
  function snapshot(toFiles) {
    var serial = ++snapshotSerial
    var stamp = Date.now()
    var result = { stamp: stamp, shown: root.shown, panels: {} }
    var list = panels.instances || []
    var waiting = 0
    function finish() {
      if (waiting > 0 || serial !== root.snapshotSerial) return
      snapshotFile.setText(JSON.stringify(result) + "\n")
    }
    for (var i = 0; i < list.length; i++) {
      var panel = list[i]
      if (!panel || !panel.visible) continue
      waiting++
      ;(function(p) {
        var file = toFiles ? root.snapshotDir + "/cards-" + p.screenName + ".png" : ""
        if (!p.snapshotTo(file, function(geom) {
          if (geom) result.panels[p.screenName] = geom
          waiting--
          finish()
        })) waiting--
      })(panel)
    }
    finish()
  }

  // ------------------------------------------------------------------ panels

  Variants {
    id: panels
    model: Quickshell.screens

    DesktopPanel {
      required property var modelData
      screen: modelData
      screenName: modelData.name
      omasense: root
    }
  }
}
