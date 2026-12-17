import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import "components"
import "cards"
import "components/Fmt.js" as Fmt

// The dashboard on one monitor: a layer-shell surface on the Bottom layer,
// above the wallpaper and below every window, pinned to a top corner. It
// respects the bar's exclusive zone, so it starts just under the bar.
PanelWindow {
  id: panel

  property var omasense: null
  // Handed to the cards (an instance's own `panel` would shadow the id).
  readonly property var dashboard: panel
  property string screenName: ""
  readonly property var s: omasense ? omasense.sample : null
  readonly property var h: omasense ? omasense.history : ({})
  readonly property var pal: omasense ? omasense.pal : ({})
  readonly property bool ready: s !== null
  readonly property int cardWidth: 380
  readonly property int gap: 10
  readonly property int edge: 16

  visible: !remapping && (omasense ? omasense.shown && omasense.showOn(screenName) : false)
  color: "transparent"
  exclusionMode: ExclusionMode.Normal
  WlrLayershell.layer: WlrLayer.Bottom
  // Hyprland blurs what is behind "bfcavaco-omasense" only (looknfeel.lua).
  // A layer surface keeps the namespace it was made with, so a change of
  // blur unmaps the panel for a moment and maps a new surface.
  readonly property string layerName: omasense && !omasense.blur ? "bfcavaco-omasense-clear" : "bfcavaco-omasense"
  WlrLayershell.namespace: layerName
  property bool remapping: false
  onLayerNameChanged: {
    remapping = true
    keepSettled = true
    remapTimer.restart()
  }
  Timer {
    id: remapTimer
    interval: 50
    onTriggered: panel.remapping = false
  }
  // A full-screen layer the shell maps on the same level later (Omarchy's
  // background cover after a shell restart) sits above the panel and takes
  // its clicks. Mapped again after it, the panel is on top once more.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name !== "openlayer" || panel.remapping || !panel.visible) return
      var ns = event.data
      if (ns.indexOf("bfcavaco-omasense") === 0) return
      if (ns !== "omarchy-background") return
      coverRemap.restart()
    }
  }
  Timer {
    id: coverRemap
    interval: 300
    onTriggered: {
      // Still laying itself out (the cover opens as the shell starts), it
      // goes on settling as any panel that maps.
      panel.keepSettled = panel.settled
      panel.remapping = true
      remapTimer.restart()
    }
  }
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  // As wide as the screen, so the cards can slide across it with the desktop
  // (below); only the cards take clicks. The side is a distance from the left
  // edge, so a switch of side can slide the panel across the screen.
  anchors {
    top: true
    left: true
    right: true
  }
  mask: Region { item: columns }
  readonly property bool onRight: omasense ? omasense.side === "right" : true
  readonly property int sideX: onRight
    ? Math.max(edge, (screen ? screen.width : 2560) - implicitWidth - edge)
    : edge
  property int slideX: sideX
  margins {
    top: edge
  }
  // Glides when the side changes; settles at once when it is only the
  // screen or the panel's own width that changed.
  property bool shownOnRight: onRight
  onSideXChanged: {
    if (onRight !== shownOnRight || slideAnim.running) {
      if (shownOnRight !== onRight) crossFade.restart()
      shownOnRight = onRight
      slideAnim.stop()
      slideAnim.from = slideX
      slideAnim.to = sideX
      slideAnim.start()
    } else {
      slideX = sideX
    }
  }
  // The translucent columns would show through each other where they
  // cross, so the secondary one steps out of the way while they pass.
  SequentialAnimation {
    id: crossFade
    NumberAnimation { target: colB; property: "opacity"; to: 0; duration: panel.dur(140); easing.type: Easing.OutCubic }
    PauseAnimation { duration: panel.dur(220) }
    NumberAnimation { target: colB; property: "opacity"; to: 1; duration: panel.dur(180); easing.type: Easing.OutCubic }
  }

  NumberAnimation {
    id: slideAnim
    target: panel
    property: "slideX"
    duration: panel.dur(520)
    easing.type: Easing.InOutCubic
  }

  implicitWidth: panel.cardWidth * 2 + panel.gap

  // ------------------------------------------------- desktop switch slide
  //
  // The cards are on every desktop, so they go with the desktop when it
  // changes: Hyprland slides the windows out and the next desktop's in, and
  // the cards do the same, at the same speed and curve (read from Hyprland's
  // "workspaces" animation). The cards coming in are the live ones; the ones
  // going out are a picture of them.
  property bool wsAnimEnabled: true
  property bool wsAnimVertical: false
  property int wsAnimMs: 300
  property var wsAnimCurve: [0.23, 1, 0.32, 1, 1, 1]
  Process {
    running: true
    command: ["hyprctl", "-j", "animations"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var data = JSON.parse(text)
          var list = Array.isArray(data) && Array.isArray(data[0]) ? data[0] : []
          var curves = Array.isArray(data) && Array.isArray(data[1]) ? data[1] : []
          for (var i = 0; i < list.length; i++) {
            if (list[i].name !== "workspaces") continue
            var a = list[i]
            panel.wsAnimEnabled = a.enabled !== false && String(a.style || "slide").indexOf("slide") === 0
            panel.wsAnimVertical = String(a.style || "").indexOf("vert") !== -1
            if (a.speed > 0) panel.wsAnimMs = Math.round(a.speed * 100)
            for (var j = 0; j < curves.length; j++)
              if (curves[j].name === a.bezier) panel.wsAnimCurve = [curves[j].X0, curves[j].Y0, curves[j].X1, curves[j].Y1, 1, 1]
          }
        } catch (e) {}
      }
    }
  }
  readonly property int wsId: hyprMonitor && hyprMonitor.activeWorkspace ? hyprMonitor.activeWorkspace.id : 0
  property int lastWsId: 0
  property int wsDir: 1
  property real wsProgress: 1
  readonly property bool wsSliding: wsSlide.running
  readonly property real wsSpan: wsAnimVertical ? (screen ? screen.height : 1440) : (screen ? screen.width : 2560)
  onWsIdChanged: {
    var prev = lastWsId
    lastWsId = wsId
    // With the Omaspaces overview up, its zoom carries the cards into the
    // new desktop: both overviews switch while their layers are still
    // announced (the native one says closelayer only once shut), so the
    // cards stay put instead of sliding over the zoom.
    var overview = omasense ? omasense.overviewOpen : false
    if (prev <= 0 || wsId <= 0 || !visible || !animate || !wsAnimEnabled || overview) {
      wsSlide.stop()
      wsProgress = 1
      return
    }
    wsDir = wsId > prev ? 1 : -1
    wsSlide.restart()
  }
  NumberAnimation {
    id: wsSlide
    target: panel
    property: "wsProgress"
    from: 0
    to: 1
    duration: Style.duration(panel.wsAnimMs)
    easing.type: Easing.Bezier
    easing.bezierCurve: panel.wsAnimCurve
  }
  // Where the live cards are (coming in) and the picture (going out).
  readonly property real wsInShift: wsSliding ? wsDir * (1 - wsProgress) * wsSpan : 0
  readonly property real wsOutShift: wsSliding ? -wsDir * wsProgress * wsSpan : 0
  // In the fill layout the surface keeps the height the screen leaves
  // free: a card that unfolds (the settings) takes its room from the charts
  // frame by frame, instead of resizing the whole surface on every frame.
  // When the charts have no height left to give, the open settings push
  // the last card off the bottom of the screen rather than growing it.
  implicitHeight: fill ? Math.max(60, availableHeight) : Math.max(60, colA.implicitHeight, colB.implicitHeight)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // One sample's worth of scroll takes exactly one interval (plus a hair,
  // so a sample arriving a little late never leaves the strip standing).
  // Live values glide for a little longer than one interval, so they are
  // always moving towards the latest sample and never sit still waiting.
  readonly property bool animate: omasense ? omasense.animate : true
  property bool settingsOpen: false
  // The cards list in the settings, folded by default.
  property bool cardsOpen: false
  // While the settings (or the cards list in them) fold open or shut, the
  // charts give up (or take back) the same height at the same pace, so the
  // main column keeps its length and nothing below jumps. The layout is
  // worked out once, as the fold starts, from where the folds will end; the
  // charts then glide to it on the folds' own curve (220 ms, OutCubic).
  readonly property bool folding: foldTimer.running
  Timer { id: foldTimer; interval: 320 }
  onSettingsOpenChanged: foldStart()
  onCardsOpenChanged: foldStart()
  function foldStart() {
    foldTimer.restart()
    if (!settled || !fill || !ready) return
    // What each folding block adds to its column now and once folded: its
    // height plus the spacing it brings while shown (see the blocks).
    var open = settingsOpen ? 1 : 0
    var hostNow = hostBlock.visible ? hostBlock.height + 8 : 0
    var hostEnd = (hostBlock.full + 8) * (1 - open)
    var listNow = cardList.visible ? cardList.height + 6 : 0
    var listEnd = (cardList.full + 6) * (cardsOpen ? 1 : 0)
    var paneNow = settingsPane.visible ? settingsPane.height + 8 : 0
    var paneEnd = (settingsCol.implicitHeight - listNow + listEnd + 12) * open
    layoutPass(hostEnd - hostNow + paneEnd - paneNow)
  }
  function cardOn(key) { return omasense ? omasense.cardShown(key) : true }
  // Every card but the overview, which holds these settings.
  readonly property var cardKeys: ["cpu", "gpu", "memory", "network", "storage", "sensors", "processes", "services"]
  readonly property int glideMs: !moving ? 0 : omasense ? omasense.interval * 1000 + 150 : 5150
  readonly property int slideMs: !moving ? 0 : omasense ? omasense.interval * 1000 + 40 : 5040

  // ------------------------------------------------------ nobody looking
  //
  // The strip, the gliding values and the fan keep the panel drawing a new
  // full-screen frame 60 times a second, and Hyprland composing (and
  // blurring) it. Where nobody sees the cards they stop: under windows,
  // under a full-screen window, on a monitor that is off, and while the
  // Omaspaces overview is open (its zoom draws every desktop, and is
  // smoother without the panels repainting). Values still change once per
  // sample; the strip picks up where it would be when the cards show again.
  readonly property bool moving: animate && !paused
  readonly property bool paused: !visible || covered
    || (omasense ? omasense.overviewOpen : false)
    || (hyprMonitor && hyprMonitor.lastIpcObject ? hyprMonitor.lastIpcObject.dpmsStatus === false : false)
  // Windows of the desktop on show, from Hyprland's window records (the
  // Service refreshes them when windows open, close or move). Settled a
  // moment after the last change, so a refresh landing one window at a
  // time never flickers the cards between moving and still.
  readonly property bool coveredNow: {
    var ws = hyprMonitor ? hyprMonitor.activeWorkspace : null
    var mon = hyprMonitor ? hyprMonitor.lastIpcObject : null
    if (!ws || !mon || mon.x === undefined) return false
    if (ws.hasFullscreen) return true
    var list = ws.toplevels ? ws.toplevels.values : []
    var rects = []
    for (var i = 0; i < list.length; i++) {
      var o = list[i].lastIpcObject
      if (!o || !o.at || !o.size || o.hidden || o.mapped === false) continue
      rects.push([o.at[0], o.at[1], o.size[0], o.size[1]])
    }
    // A couple of pixels in, for borders and rounded corners.
    return Fmt.covers(rects, mon.x + sideX + 2, mon.y + reserved[1] + edge + 2,
      implicitWidth - 4, implicitHeight - 4)
  }
  property bool covered: false
  onCoveredNowChanged: coverTimer.restart()
  Timer {
    id: coverTimer
    interval: 120
    onTriggered: panel.covered = panel.coveredNow
  }
  // Every duration in the panel, so the animations setting stops them all.
  function dur(ms) { return animate ? Style.duration(ms) : 0 }

  // ------------------------------------------------------------ fill layout
  //
  // Both columns stretch to the height the screen leaves free (less what a
  // bar or other panel reserves). The main column hands the spare height to
  // its line charts; the other one to more process and service rows.

  readonly property var hyprMonitor: screen ? Hyprland.monitorFor(screen) : null
  readonly property var reserved: {
    var o = hyprMonitor ? hyprMonitor.lastIpcObject : null
    return o && o.reserved && o.reserved.length === 4 ? o.reserved : [0, 0, 0, 0]
  }
  readonly property int availableHeight: Math.max(400,
    (screen ? screen.height : 1440) - reserved[1] - reserved[3] - edge * 2)

  readonly property bool fill: !(omasense && omasense.compact)
  // The height the layout gives each chart, and the height they show: the
  // same, but for the glide while the settings fold.
  property int layoutBonus: 0
  property real chartBonus: layoutBonus
  Behavior on chartBonus {
    enabled: panel.folding
    NumberAnimation { duration: panel.dur(220); easing.type: Easing.OutCubic }
  }
  property int procRows: 6
  property int svcRows: 8
  // Pixels left under the last service row, less than one row: spread over
  // the rows so the column still ends at the bottom of the screen.
  property int svcPad: 0

  function stackHeight(column) {
    var total = 0
    var shown = 0
    for (var i = 0; i < column.children.length; i++) {
      var c = column.children[i]
      if (!c.visible) continue
      total += c.implicitHeight
      shown++
    }
    return total + Math.max(0, shown - 1) * gap
  }

  function relayout() {
    if (!ready) return
    // Not while the settings fold: foldStart laid out the end already.
    if (folding) { scheduleRelayout(); return }
    var before = layoutBonus + "/" + procRows + "/" + svcRows
    layoutPass(0)
    // Still settling while a pass changes something.
    if (!settled && before !== layoutBonus + "/" + procRows + "/" + svcRows) settleTimer.restart()
  }
  // growA: how much the main column is about to grow (a fold under way).
  function layoutPass(growA) {
    if (!fill) {
      layoutBonus = 0; procRows = 4; svcRows = 0; svcPad = 0
      return
    }
    // Main column: the spare height goes to the line charts, evenly.
    var charts = [cpuCard, gpuCard, memCard, netCard, diskCard].filter(function(c) { return c.visible }).length
    var spareA = availableHeight - stackHeight(colA) - (growA || 0)
    var bonus = charts ? Math.max(0, Math.floor(chartBonus + spareA / charts)) : 0
    if (bonus !== layoutBonus) layoutBonus = bonus

    // Other column: rows for processes first, the rest for services; all
    // of it to whichever of the two is shown alone.
    var procOn = procCard.visible, svcOn = svcCard.visible
    var prh = procCard.rowHeight, srh = svcCard.rowHeight
    var spareB = availableHeight - stackHeight(colB)
    var free = spareB + (procOn ? procRows * prh : 0) + (svcOn ? svcRows * srh + svcPad : 0)
    var svcMax = svcCard.sv ? svcCard.sv.list.length : 0
    var procs = procRows, svcs = svcRows
    if (procOn && svcOn) {
      procs = Math.max(4, Math.min(20, Math.floor(free * 0.42 / prh)))
      svcs = Math.max(0, Math.min(svcMax, Math.floor((free - procs * prh) / srh)))
    } else if (procOn) {
      procs = Math.max(4, Math.min(48, Math.floor(free / prh)))
    } else if (svcOn) {
      svcs = Math.max(0, Math.min(svcMax, Math.floor(free / srh)))
    }
    // While rows are left out, the height a whole row no longer fits in
    // goes to the rows shown instead of leaving the card short.
    var pad = svcOn && svcs > 0 && svcs < svcMax
      ? Math.max(0, Math.min(srh - 1, Math.floor(free - (procOn ? procs * prh : 0) - svcs * srh))) : 0
    if (procs !== procRows) procRows = procs
    if (svcs !== svcRows) svcRows = svcs
    if (pad !== svcPad) svcPad = pad
  }

  Timer {
    id: relayoutTimer
    interval: 80
    onTriggered: panel.relayout()
  }
  function scheduleRelayout() { relayoutTimer.restart() }
  onAvailableHeightChanged: scheduleRelayout()
  // Recheck on every sample too: a change that leaves a column's height as
  // it is (the services list coming back after an empty answer) would
  // otherwise never prompt a new layout, and the panel would stay short.
  Connections {
    target: panel.omasense
    function onRevisionChanged() { panel.scheduleRelayout() }
  }
  onReadyChanged: { scheduleRelayout(); if (!settled) settleTimer.restart() }

  // A panel that comes up (at start, or shown again on a monitor) lays
  // itself out unseen: its cards change height over a few passes, and
  // that should not show. Once a pass changes nothing for a while it
  // appears, easing in from a touch larger. A blur change remaps the
  // surface but keeps the layout, so it shows straight away.
  property bool settled: false
  property bool keepSettled: false
  // Hidden while the panel is unmapped, so it is already out of sight
  // the moment it maps again.
  onVisibleChanged: {
    if (keepSettled) {
      if (visible) {
        keepSettled = false
        if (!settled) settleTimer.restart()
      }
      return
    }
    if (!visible) {
      settleTimer.stop()
      settled = false
      return
    }
    scheduleRelayout()
    settleTimer.restart()
  }
  Timer {
    id: settleTimer
    interval: 450
    running: true
    onTriggered: if (panel.ready) panel.settled = true; else restart()
  }
  onFillChanged: scheduleRelayout()

  // The main column sits against the screen edge; the two columns trade
  // places, gliding past each other, while the panel crosses the screen.
  // A picture of the cards for the desktop overview (Service.snapshot): `done`
  // gets where they sit on the screen, or null. With a `file` it is saved
  // there as PNG, which holds up the whole shell (the encoding runs on the
  // thread every plugin shares); without, it stays in memory and geom.url
  // names it for an Image in this shell, until the next picture replaces it.
  property var heldGrab: null
  function snapshotTo(file, done) {
    if (!visible || columns.width <= 0 || columns.height <= 0) return false
    return columns.grabToImage(function(result) {
      var geom = {
        x: Math.round(panel.slideX),
        y: Math.round(panel.reserved[1] + panel.edge),
        w: Math.round(columns.width),
        h: Math.round(columns.height)
      }
      if (file) {
        if (!result.saveToFile(file)) { done(null); return }
        geom.file = file
      } else {
        // The picture an Image already shows stays with it; the old one is
        // let go now rather than whenever the garbage collector runs.
        var old = panel.heldGrab
        panel.heldGrab = result
        geom.url = String(result.url)
        if (old) old.destroy()
      }
      done(geom)
    })
  }

  ShaderEffectSource {
    sourceItem: panel.wsSliding ? columns : null
    live: true
    visible: panel.wsSliding
    x: columns.x - (panel.wsAnimVertical ? 0 : panel.wsInShift - panel.wsOutShift)
    y: columns.y - (panel.wsAnimVertical ? panel.wsInShift - panel.wsOutShift : 0)
    width: columns.width
    height: columns.height
    opacity: columns.opacity
  }

  Item {
    id: columns
    x: panel.slideX + (panel.wsAnimVertical ? 0 : panel.wsInShift)
    y: panel.wsAnimVertical ? panel.wsInShift : 0
    width: panel.implicitWidth
    height: panel.implicitHeight
    opacity: panel.settled ? 1 : 0
    scale: panel.settled ? 1 : 1.04
    transformOrigin: panel.onRight ? Item.TopRight : Item.TopLeft
    Behavior on opacity { NumberAnimation { duration: panel.dur(220); easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: panel.dur(260); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

    Column {
      id: colA
      z: 1
      x: panel.onRight ? panel.cardWidth + panel.gap : 0
      Behavior on x { NumberAnimation { duration: panel.dur(520); easing.type: Easing.InOutCubic } }
      width: panel.cardWidth
      spacing: panel.gap
      onImplicitHeightChanged: panel.scheduleRelayout()

    // ------------------------------------------------------------ overview
    Card {
      id: overview
      // Its folds animate themselves.
      glideHeight: false
      pal: panel.pal
      order: 0
      ready: panel.ready

      // Host, system and uptime. With the settings open they slide up out
      // of the way, and the version and buttons take the top of the card.
      // At fold 1 the block is the card's row spacing short of nothing, so
      // the next row lands exactly on the top edge.
      Item {
        id: hostBlock
        width: parent.width
        readonly property real full: hostCol.implicitHeight + hostCol.y
        property real fold: panel.settingsOpen ? 1 : 0
        Behavior on fold { NumberAnimation { duration: panel.dur(220); easing.type: Easing.OutCubic } }
        // Whole pixels, so the buttons below stay on the pixel grid.
        height: Math.round((full + 8) * (1 - fold) - 8)
        opacity: Math.max(0, 1 - fold * 1.8)
        visible: opacity > 0 || fold < 1

        Column {
          id: hostCol
          // Raised so the top of the name (or logo) lines up with the top of
          // the uptime digits, on the card's inner edge.
          y: -(hostName.baselineOffset + hostInk.tightBoundingRect.y)
          width: parent.width
          spacing: 2

          // Only the host name shares its line with the uptime; the lines
          // under it use the card's full width.
          PlainText {
            id: hostName
            width: parent.width - uptimeLabel.implicitWidth - uptimeValue.implicitWidth - 18
            text: panel.s ? panel.s.host : "Omasense"
            // Hidden under the logo, but still sets the line's size and the
            // baseline the uptime sits on.
            color: overviewLogo.visible ? "transparent" : panel.pal.bright
            font.pixelSize: Style.font.display
            font.bold: true
          }
          PlainText {
            id: boardLine
            width: parent.width - deskMonitor.width - 10
            text: panel.s ? (panel.s.board || panel.s.cpuModel) : ""
            color: panel.pal.text
            font.pixelSize: Style.font.bodySmall + 2
          }
          PlainText {
            id: osLine
            width: parent.width - deskMonitor.width - 10
            text: panel.s ? panel.s.os + " · " + panel.s.kernel : ""
            color: panel.pal.muted
            font.pixelSize: Style.font.caption + 2
          }
        }

        // On an Omarchy host named "omarchy", the Omarchy wordmark in a
        // gradient of the theme's colours, drawn over the name's own ink.
        TextMetrics {
          id: hostInk
          font: hostName.font
          text: hostName.text
        }
        Item {
          id: overviewLogo
          readonly property string svg: (Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy") + "/logo.svg"
          visible: !!(panel.s && String(panel.s.host).toLowerCase() === "omarchy") && logoImg.status === Image.Ready
          x: hostName.x + hostInk.tightBoundingRect.x
          y: hostCol.y + hostName.y + hostName.baselineOffset + hostInk.tightBoundingRect.y
          height: hostInk.tightBoundingRect.height
          width: height * 1215 / 285

          Image {
            id: logoImg
            anchors.fill: parent
            source: "file://" + overviewLogo.svg
            sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
            fillMode: Image.PreserveAspectFit
            smooth: true
            visible: false
            layer.enabled: true
          }
          Rectangle {
            id: logoGradient
            anchors.fill: parent
            visible: false
            layer.enabled: true
            gradient: Gradient {
              orientation: Gradient.Horizontal
              GradientStop { position: 0.0; color: panel.pal.accent }
              GradientStop { position: 0.5; color: panel.pal.magenta }
              GradientStop { position: 1.0; color: panel.pal.cyan }
            }
          }
          MultiEffect {
            anchors.fill: parent
            source: logoGradient
            maskEnabled: true
            maskSource: logoImg
            // Follow the mask's own antialiased alpha.
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
          }
        }

        // A small monitor with the number of the desktop showing on this
        // screen, as the bar numbers it (slot 10 is 0), right of the two
        // lines under the name, above the buttons.
        Item {
          id: deskMonitor
          readonly property int slot: panel.wsId > 0 ? (panel.wsId - 1) % 10 + 1 : 0
          readonly property real lineTop: hostCol.y + boardLine.y
          readonly property real lineSpan: osLine.y + osLine.height - boardLine.y
          visible: slot > 0
          anchors.right: parent.right
          // A touch taller than the two lines, overhanging both equally.
          y: lineTop - 3
          height: lineSpan + 6
          width: Math.round(lineSpan * 1.5)

          Rectangle {
            id: deskScreen
            width: parent.width
            height: Math.round(parent.height * 0.8)
            radius: 4
            color: Qt.alpha(panel.pal.accent, 0.14)
            border.width: 1.5
            border.color: Qt.alpha(panel.pal.accent, 0.55)

            // Centred on the ink of the digit, not on the line box (which
            // has room for descenders, so the digit sat too high).
            PlainText {
              id: deskNumber
              anchors.horizontalCenter: parent.horizontalCenter
              // The glyph renders a pixel below where its metrics put it
              // (measured on the drawn card), hence the - 1.
              y: Math.round(deskScreen.height / 2 - deskInk.tightBoundingRect.y - deskInk.tightBoundingRect.height / 2) - baselineOffset - 1
              text: deskMonitor.slot === 10 ? "0" : String(deskMonitor.slot)
              color: panel.pal.accent
              font.pixelSize: Math.round(deskScreen.height * 0.62)
              font.bold: true
              elide: Text.ElideNone
            }
            TextMetrics {
              id: deskInk
              font: deskNumber.font
              text: deskNumber.text
            }
          }
          // Neck and foot.
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: deskScreen.height
            width: 3
            height: Math.max(1, parent.height - deskScreen.height - 2)
            color: Qt.alpha(panel.pal.accent, 0.55)
          }
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            width: Math.round(parent.width * 0.4)
            height: 2
            radius: 1
            color: Qt.alpha(panel.pal.accent, 0.55)
          }
        }


        // Uptime in the top right corner, label before value on one baseline.
        PlainText {
          id: uptimeValue
          anchors.right: parent.right
          // Top of the digits on the card's inner edge, so the gap above
          // matches the gap to its right.
          y: -(baselineOffset + uptimeInk.tightBoundingRect.y)
          text: panel.s ? Fmt.uptime(panel.s.uptime) : "—"
          color: panel.pal.accent
          font.pixelSize: Style.font.subtitle + 2
          font.bold: true
          elide: Text.ElideNone
        }
        TextMetrics {
          id: uptimeInk
          font: uptimeValue.font
          text: "0123456789"
        }
        PlainText {
          id: uptimeLabel
          anchors.right: uptimeValue.left
          anchors.rightMargin: 6
          anchors.baseline: uptimeValue.baseline
          text: strings.t("uptime")
          color: panel.pal.muted
          font.pixelSize: Style.font.caption + 2
          elide: Text.ElideNone
        }
      }

      // The plugin's version, and the card's buttons. The refresh rate
      // is in the settings.
      Item {
        width: parent.width
        // As tall as the buttons, or as the clock and version stacked on
        // the left when the clock shows, measured from the top of the
        // clock's digits: that ink then sits on the card's inner edge (or
        // a row's spacing below the block above), like the host name.
        readonly property real leftFull: versionText.baselineOffset + 2 + clockTime.implicitHeight
          - (clockTime.baselineOffset + clockInk.tightBoundingRect.y)
        height: Math.round(buttons.implicitHeight
          + Math.max(0, leftFull - buttons.implicitHeight) * clockRow.fold)

        TextMetrics {
          id: clockInk
          font: clockTime.font
          text: "0123456789:"
        }

        // The date and time above the version while no bar holds space on
        // this screen (the bar hidden or set to hide itself), when nothing
        // else on screen tells the time.
        Row {
          id: clockRow
          readonly property bool shown: panel.reserved[1] === 0 && panel.reserved[3] === 0
          property real fold: shown ? 1 : 0
          Behavior on fold { NumberAnimation { duration: panel.dur(200); easing.type: Easing.OutCubic } }
          property date now: new Date()
          readonly property var loc: Qt.locale(Commons.I18n.formatLocale)
          anchors.left: parent.left
          anchors.bottom: versionText.top
          anchors.bottomMargin: 2
          spacing: 8
          opacity: fold
          visible: fold > 0

          Timer {
            // Ticks on the minute.
            running: clockRow.shown
            repeat: true
            triggeredOnStart: true
            interval: 1000
            onTriggered: {
              var d = new Date()
              if (d.getMinutes() !== clockRow.now.getMinutes() || d.getHours() !== clockRow.now.getHours()
                  || d.getDate() !== clockRow.now.getDate()) clockRow.now = d
            }
          }
          PlainText {
            id: clockTime
            text: clockRow.loc.toString(clockRow.now, clockRow.loc.timeFormat(Locale.ShortFormat))
            color: panel.pal.accent
            font.pixelSize: Style.font.subtitle + 2
            font.bold: true
            elide: Text.ElideNone
          }
          PlainText {
            anchors.baseline: clockTime.baseline
            text: clockRow.loc.toString(clockRow.now, "ddd, d MMM")
            color: panel.pal.text
            font.pixelSize: Style.font.bodySmall + 2
            elide: Text.ElideNone
          }
        }

        PlainText {
          id: versionText
          anchors.left: parent.left
          // Its baseline on the buttons' bottom edge: the text has no
          // descenders, so its ink ends where they do.
          anchors.baseline: buttons.bottom
          text: panel.omasense && panel.omasense.version ? "Omasense v" + panel.omasense.version : ""
          color: panel.pal.muted
          font.pixelSize: Style.font.caption + 1
          elide: Text.ElideNone
        }

        Row {
          id: buttons
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          spacing: 5
          // Shown only while there is a newer version on GitHub.
          Chip {
            readonly property string st: panel.omasense ? panel.omasense.updateState : "idle"
            visible: st === "available" || st === "updating" || st === "failed"
            pal: panel.pal
            // Icon only, like its neighbours, tinted like the process
            // table's buttons: the accent while an update waits, the
            // warning colour with a warning sign if one failed.
            tint: st === "failed" ? panel.pal.warn : panel.pal.accent
            text: st === "failed" ? "\u{F0026}" : st === "updating" ? "\u{F0450}" : "\u{F01DA}"
            onClicked: if (st !== "updating") panel.omasense.applyUpdate()
          }
          // Opens Omasense as a window: every card in tabs, process table.
          Chip {
            pal: panel.pal
            height: sideChip.height
            width: height
            ChipIcon { anchors.fill: parent; kind: "window"; color: parent.tinted ? parent.wash : (panel.pal.text || "white") }
            selected: panel.omasense ? panel.omasense.windowOpen : false
            onClicked: panel.omasense.windowOpen = !panel.omasense.windowOpen
          }
          Chip {
            id: sideChip
            pal: panel.pal
            // Sized like the font icon it replaces, so the row keeps its size.
            implicitHeight: 26
            implicitWidth: 26
            ChipIcon {
              anchors.fill: parent
              kind: "side"
              fillLeft: !!(panel.omasense && panel.omasense.side === "right")
              color: panel.pal.text || "white"
            }
            onClicked: panel.omasense.updateSetting("side", panel.omasense.side === "right" ? "left" : "right")
          }
          // Opens the settings under the buttons: a chevron pointing down,
          // turning to point up while they are open. Drawn rather than a
          // font glyph, so it sits dead centre (see the close button).
          Chip {
            id: settingsChip
            pal: panel.pal
            selected: panel.settingsOpen
            height: sideChip.height
            width: height
            onClicked: panel.settingsOpen = !panel.settingsOpen
            ChipIcon {
              anchors.fill: parent
              kind: "chevron"
              color: settingsChip.tinted ? settingsChip.wash : (panel.pal.text || "white")
              // Turning a whole canvas half round lands every pixel on a
              // pixel, so pointing up it is as exact as pointing down.
              rotation: panel.settingsOpen ? 180 : 0
              Behavior on rotation { NumberAnimation { duration: panel.dur(220); easing.type: Easing.OutCubic } }
            }
          }
          // Closes Omasense on every screen, after a second click to
          // confirm: the first turns it into a warning that asks, and it
          // goes back to the plain button if nothing follows in 4 seconds.
          // `omarchy-shell bfcavaco.omasense show` (or the next shell
          // start, with autostart on) brings it back.
          Chip {
            id: closeChip
            property bool asking: false
            pal: panel.pal
            // Red, see-through, the cross in bold; stronger while it asks.
            tint: asking ? panel.pal.bad : panel.pal.red
            // The cross is drawn (ChipIcon), not a font glyph.
            text: asking ? strings.t("close.confirm").toUpperCase() : ""
            inkCentred: true
            // Capitals 10 px tall: an even height, which centres in the
            // 26 px chip (9 px left a pixel over on one side).
            pixelSize: Style.font.caption + 3
            // As big as the buttons beside the version (an empty label is
            // shorter than an icon's line).
            height: sideChip.height
            width: asking ? implicitWidth : height
            // Grows into the word when it asks, and shrinks back; the word
            // is cut to the chip while it grows.
            clip: true
            Behavior on width { NumberAnimation { duration: panel.dur(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
            ChipIcon {
              anchors.fill: parent
              visible: !closeChip.asking
              kind: "close"
              // Bold, and smaller than the other icons so it does not crowd
              // the red disc.
              stroke: 3
              size: 0.1
              color: closeChip.wash
            }
            onClicked: {
              if (!asking) { asking = true; closeTimer.restart(); return }
              asking = false
              closeTimer.stop()
              panel.omasense.shown = false
            }
            Timer {
              id: closeTimer
              interval: 4000
              onTriggered: closeChip.asking = false
            }
          }
        }
      }

      // Settings, folded under the buttons.
      Item {
        id: settingsPane
        width: parent.width
        // Folds like the blocks above it, so the cards list unfolding
        // inside it shows at once rather than through a second glide. Shut,
        // it is the card's row spacing short of nothing, so the spacing
        // comes in with it and never jumps.
        property real fold: panel.settingsOpen ? 1 : 0
        Behavior on fold { NumberAnimation { duration: panel.dur(220); easing.type: Easing.OutCubic } }
        height: (settingsCol.implicitHeight + 12) * fold - 8
        visible: fold > 0
        clip: true
        opacity: panel.settingsOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: panel.dur(panel.settingsOpen ? 180 : 120); easing.type: Easing.OutCubic } }

        Column {
          id: settingsCol
          y: 4
          width: parent.width
          spacing: 8

          Rectangle { width: parent.width; height: 1; color: panel.pal.faint }

          SettingRow {
            label: strings.t("set.animations")
            Toggle {
              pal: panel.pal
              checked: panel.omasense ? panel.omasense.animate : true
              onToggled: value => panel.omasense.updateSetting("animations", value)
            }
          }
          SettingRow {
            label: strings.t("set.transparency")
            Row {
              spacing: 8
              Slider {
                id: transSlider
                anchors.verticalCenter: parent.verticalCenter
                width: 140
                pal: panel.pal
                from: 0; to: 0.8; stepSize: 0.01
                value: panel.omasense ? 1 - panel.omasense.cardOpacity : 0.22
                onMoved: v => panel.omasense.updateSetting("opacity", Math.round((1 - v) * 100) / 100, false)
                onCommitted: v => panel.omasense.updateSetting("opacity", Math.round((1 - v) * 100) / 100)
              }
              PlainText {
                anchors.verticalCenter: parent.verticalCenter
                width: 36
                horizontalAlignment: Text.AlignRight
                text: Math.round(transSlider.value * 100) + "%"
                color: panel.pal.muted
                font.pixelSize: Style.font.caption + 2
                elide: Text.ElideNone
              }
            }
          }
          SettingRow {
            label: strings.t("set.blur")
            Toggle {
              pal: panel.pal
              checked: panel.omasense ? panel.omasense.blur : true
              onToggled: value => panel.omasense.updateSetting("blur", value)
            }
          }
          SettingRow {
            label: strings.t("set.autostart")
            Toggle {
              pal: panel.pal
              checked: panel.omasense ? panel.omasense.autostart : true
              onToggled: value => panel.omasense.updateSetting("autostart", value)
            }
          }
          SettingRow {
            label: strings.t("set.updates")
            Toggle {
              pal: panel.pal
              checked: panel.omasense ? panel.omasense.checkUpdates : true
              onToggled: value => panel.omasense.updateSetting("updates", value)
            }
          }
          SettingRow {
            label: strings.t("set.refresh")
            Row {
              spacing: 4
              Repeater {
                model: panel.omasense ? panel.omasense.intervals : []
                Chip {
                  required property var modelData
                  pal: panel.pal
                  text: modelData < 1 ? Math.round(modelData * 1000) + "ms" : modelData + "s"
                  selected: panel.omasense.interval === modelData
                  onClicked: panel.omasense.updateSetting("interval", modelData)
                }
              }
            }
          }
          Column {
            width: parent.width
            spacing: 6
            // Folded by default: the line opens the list, its chevron
            // turning to point down.
            Item {
              width: parent.width
              height: cardsLabel.implicitHeight
              PlainText {
                id: cardsLabel
                text: strings.t("set.cards")
                color: panel.pal.text
                font.pixelSize: Style.font.caption + 2
              }
              PlainText {
                anchors.right: parent.right
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                text: "\u{F0142}"
                color: cardsMouse.containsMouse ? panel.pal.text : panel.pal.muted
                font.pixelSize: Style.font.body + 2
                elide: Text.ElideNone
                rotation: panel.cardsOpen ? 90 : 0
                Behavior on rotation { NumberAnimation { duration: panel.dur(200); easing.type: Easing.OutCubic } }
              }
              MouseArea {
                id: cardsMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: panel.cardsOpen = !panel.cardsOpen
              }
            }
            // One card per line with its switch on the right, in a rounded
            // frame; three lines show, the rest scroll. It slides open
            // (fold 0) and shut (fold 1); shut, it is the column's spacing
            // short of nothing, so the next row closes up exactly.
            Rectangle {
              id: cardList
              width: parent.width
              readonly property int rowH: 26
              readonly property real full: Math.min(3, panel.cardKeys.length) * rowH + 8
              property real fold: panel.cardsOpen ? 0 : 1
              Behavior on fold { NumberAnimation { duration: panel.dur(220); easing.type: Easing.OutCubic } }
              height: (full + 6) * (1 - fold) - 6
              opacity: Math.max(0, 1 - fold * 1.6)
              visible: fold < 1
              radius: 10
              color: Qt.rgba(1, 1, 1, 0.03)
              border.width: 1
              border.color: Qt.rgba(1, 1, 1, 0.10)
              clip: true
              Flickable {
                id: cardFlick
                anchors.fill: parent
                anchors.topMargin: 4
                anchors.bottomMargin: 4
                anchors.leftMargin: 10
                anchors.rightMargin: 4
                clip: true
                contentWidth: width
                contentHeight: cardRows.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                Column {
                  id: cardRows
                  width: cardFlick.width - 10
                  Repeater {
                    model: panel.cardKeys
                    Item {
                      id: cardRow
                      required property string modelData
                      // The card itself, for its icon and colour.
                      readonly property var card: ({ cpu: cpuCard, gpu: gpuCard, memory: memCard, network: netCard,
                        storage: diskCard, sensors: sensorCard, processes: procCard, services: svcCard })[modelData]
                      width: cardRows.width
                      height: cardList.rowH
                      PlainText {
                        id: cardIcon
                        width: 22
                        anchors.verticalCenter: parent.verticalCenter
                        text: cardRow.card ? cardRow.card.icon : ""
                        color: cardRow.card ? cardRow.card.accent : panel.pal.muted
                        font.pixelSize: Style.font.body + 1
                        elide: Text.ElideNone
                      }
                      SettingRow {
                        x: cardIcon.width
                        width: parent.width - cardIcon.width
                        anchors.verticalCenter: parent.verticalCenter
                        label: strings.t(modelData)
                        Toggle {
                          pal: panel.pal
                          checked: panel.cardOn(modelData)
                          onToggled: value => { if (value !== panel.cardOn(modelData)) panel.omasense.toggleCard(modelData) }
                        }
                      }
                    }
                  }
                }
              }
              // A thin scroll indicator.
              Rectangle {
                visible: cardFlick.contentHeight > cardFlick.height
                anchors.right: parent.right
                anchors.rightMargin: 4
                width: 3
                radius: 1.5
                color: Qt.rgba(1, 1, 1, 0.18)
                y: cardFlick.y + cardFlick.visibleArea.yPosition * cardFlick.height
                height: Math.max(16, cardFlick.visibleArea.heightRatio * cardFlick.height)
              }
            }
          }
          // Which monitors show the cards, when there is more than one.
          Column {
            width: parent.width
            spacing: 6
            visible: Quickshell.screens.length > 1
            PlainText {
              width: parent.width
              text: strings.t("set.screens")
              color: panel.pal.text
              font.pixelSize: Style.font.caption + 2
            }
            // In the order the monitors stand, left to right (then top to
            // bottom), not the order the outputs were connected. With the
            // cards list folded they show as tiles, one per monitor across
            // the width; with it open, as chips.
            Row {
              id: screenTiles
              visible: !panel.cardsOpen
              width: parent.width
              spacing: 6
              readonly property var screens: Quickshell.screens.slice().sort(function(a, b) { return a.x - b.x || a.y - b.y })
              Repeater {
                model: screenTiles.screens
                Rectangle {
                  id: tile
                  required property var modelData
                  readonly property bool on: panel.omasense ? panel.omasense.showOn(modelData.name) : true
                  readonly property bool here: modelData.name === panel.screenName
                  readonly property color accent: panel.pal.accent || "white"
                  width: (screenTiles.width - (screenTiles.screens.length - 1) * screenTiles.spacing) / Math.max(1, screenTiles.screens.length)
                  height: 46
                  radius: 10
                  color: on ? Qt.alpha(accent, tileMouse.containsMouse ? 0.42 : 0.24)
                     : Qt.rgba(1, 1, 1, tileMouse.containsMouse ? 0.10 : 0.04)
                  border.width: 1
                  border.color: on ? Qt.alpha(accent, 0.4) : Qt.rgba(1, 1, 1, 0.08)
                  Behavior on color { ColorAnimation { duration: panel.dur(150); easing.type: Easing.OutCubic } }
                  Column {
                    anchors.centerIn: parent
                    spacing: 0
                    PlainText {
                      anchors.horizontalCenter: parent.horizontalCenter
                      text: tile.modelData.name
                      color: tile.on ? tile.accent : panel.pal.text
                      font.pixelSize: Style.font.caption + 2
                      font.bold: tile.on
                      elide: Text.ElideNone
                    }
                    PlainText {
                      anchors.horizontalCenter: parent.horizontalCenter
                      visible: tile.here
                      text: strings.t("set.thisTile")
                      color: panel.pal.muted
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideNone
                    }
                  }
                  MouseArea {
                    id: tileMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.omasense.toggleScreen(tile.modelData.name)
                  }
                }
              }
            }
            Flow {
              visible: panel.cardsOpen
              width: parent.width
              spacing: 4
              Repeater {
                model: screenTiles.screens
                Chip {
                  required property var modelData
                  pal: panel.pal
                  text: modelData.name === panel.screenName ? strings.t("set.thisScreen").arg(modelData.name) : modelData.name
                  selected: panel.omasense ? panel.omasense.showOn(modelData.name) : true
                  onClicked: panel.omasense.toggleScreen(modelData.name)
                }
              }
            }
          }
          SettingRow {
            label: strings.t("set.position")
            Row {
              spacing: 4
              Repeater {
                model: ["left", "right"]
                Chip {
                  required property string modelData
                  pal: panel.pal
                  text: strings.t("set." + modelData)
                  selected: panel.omasense && panel.omasense.side === modelData
                  onClicked: panel.omasense.updateSetting("side", modelData)
                }
              }
            }
          }
        }
      }
    }

    // ------------------------------------------------------------------ cpu
    CpuCard { id: cpuCard; panel: dashboard; glideHeight: !panel.folding }

    // ------------------------------------------------------------------ gpu
    GpuCard { id: gpuCard; panel: dashboard; glideHeight: !panel.folding }

    // --------------------------------------------------------------- memory
    MemoryCard { id: memCard; panel: dashboard; glideHeight: !panel.folding }

    // -------------------------------------------------------------- network
    NetworkCard { id: netCard; panel: dashboard; glideHeight: !panel.folding }

    // -------------------------------------------------------------- storage
    StorageCard { id: diskCard; panel: dashboard; glideHeight: !panel.folding }

    }

    Column {
      id: colB
      x: panel.onRight ? 0 : panel.cardWidth + panel.gap
      Behavior on x { NumberAnimation { duration: panel.dur(520); easing.type: Easing.InOutCubic } }
      width: panel.cardWidth
      spacing: panel.gap
      onImplicitHeightChanged: panel.scheduleRelayout()

    // -------------------------------------------------------------- sensors
    SensorsCard { id: sensorCard; panel: dashboard }

    // ------------------------------------------------------------ processes
    ProcessesCard { id: procCard; panel: dashboard }

    // ------------------------------------------------------------- services
    ServicesCard { id: svcCard; panel: dashboard }
    }
  }
}
