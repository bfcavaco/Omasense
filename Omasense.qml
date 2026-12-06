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

  readonly property string home: Quickshell.env("HOME")
  readonly property string pluginDir: String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/$/, "")
  readonly property string configDir: (Quickshell.env("XDG_CONFIG_HOME") || home + "/.config") + "/omasense"
  readonly property string settingsPath: configDir + "/settings.json"
  readonly property string themeColorsPath: home + "/.local/state/omarchy/current/theme/colors.toml"

  // ---------------------------------------------------------------- settings

  readonly property var intervals: [0.5, 1, 2, 5, 10]
  readonly property var defaults: ({ interval: 5, side: "right", ping: "1.1.1.1", screens: [], compact: false, animations: true, opacity: 0.78, blur: true, autostart: true, hidden: [] })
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
  // The collector runs only while the panels are up.
  onShownChanged: {
    if (shown) {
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

  // omarchy-shell bfcavaco.omasense show | hide | toggle
  ShellIpc {
    target: "bfcavaco.omasense"
    function show() { root.shown = true }
    function hide() { root.shown = false }
    function toggle() { root.shown = !root.shown }
  }

  function showOn(name) {
    var list = settings.screens
    if (!Array.isArray(list) || list.length === 0) return true
    return list.indexOf(name) !== -1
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
  property var history: ({ cpu: [], gpu: [], mem: [], rx: [], tx: [], read: [], write: [] })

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
    history = {
      cpu: push(h.cpu, s.cpu.total),
      gpu: push(h.gpu, s.gpu && s.gpu.util !== null ? s.gpu.util : 0),
      mem: push(h.mem, memPct),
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
      if (!root.shown) return
      restart.interval = root.quickRestart ? 30 : 2000
      root.quickRestart = false
      restart.restart()
    }
  }

  property bool quickRestart: false

  Timer {
    id: restart
    onTriggered: collector.running = root.shown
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
    onTriggered: Hyprland.refreshMonitors()
  }

  // ------------------------------------------------------------------ panels

  Variants {
    model: Quickshell.screens

    DesktopPanel {
      required property var modelData
      screen: modelData
      screenName: modelData.name
      omasense: root
    }
  }
}
