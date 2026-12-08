import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import "components"
import "cards"

// Omasense as an ordinary window: one tab per card, each card given the
// whole window, plus a process table that can stop the user's own
// processes. It provides the same context the desktop panel gives the
// cards (sample, history, palette, motion, layout).
FloatingWindow {
  id: win

  property var omasense: null

  // ------------------------------------------------------- card context
  readonly property var host: win
  readonly property var s: omasense ? omasense.sample : null
  readonly property var h: omasense ? omasense.history : ({})
  readonly property var pal: omasense ? omasense.pal : ({})
  readonly property bool ready: s !== null
  readonly property bool animate: omasense ? omasense.animate : true
  // The desktop panel stops where nobody sees it; the window never does.
  readonly property bool moving: animate
  readonly property int glideMs: !animate ? 0 : omasense ? omasense.interval * 1000 + 150 : 5150
  readonly property int slideMs: !animate ? 0 : omasense ? omasense.interval * 1000 + 40 : 5040
  function dur(ms) { return animate ? Style.duration(ms) : 0 }
  function cardOn(key) { return true }
  property int chartBonus: 120
  // Gauges grow with the window: the desktop size up to about twice it.
  readonly property int ringSize: Math.round(Math.max(88, Math.min(180, cardHolder.width * 0.14)))
  // Per-core cards, one per row: the gauge a little larger than on the
  // desktop, its chart the full width beside it.
  readonly property int coreRing: Math.round(Math.max(84, Math.min(110, cardHolder.width * 0.05)))
  readonly property int coreChart: Math.max(50, coreRing - 26)
  // The per-core bars of the overall CPU card, about a tenth of the window.
  readonly property int coreBarsHeight: Math.round(Math.max(40, Math.min(140, height * 0.1)))
  readonly property int procRows: 20
  readonly property int svcRows: 1000
  // The services list scrolls under the card's fixed counts, in the height
  // the window leaves it.
  property int svcListHeight: 300

  // ------------------------------------------------------------- tabs
  readonly property var tabs: ["cpu", "gpu", "memory", "network", "storage", "sensors", "processes", "services"]
  // Kept on the service, so the window reopens on the last tab and IPC
  // can pick one.
  readonly property string tab: omasense && tabs.indexOf(omasense.windowTab) !== -1 ? omasense.windowTab : "cpu"
  function setTab(t) { if (omasense) omasense.windowTab = t }
  readonly property bool hasGpu: !!(s && s.gpu)

  title: "Omasense"
  color: pal.background || "#1a1b26"
  implicitWidth: 980
  implicitHeight: 780
  minimumSize: Qt.size(640, 520)

  onVisibleChanged: if (!visible && omasense) omasense.windowOpen = false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // The line charts take the height the current tab leaves over.
  function relayout() {
    var card = current()
    if (!card || !ready) return
    // The CPU tab keeps the overall card fixed on top, its chart taking a
    // share of the height, and the core list scrolls below it.
    if (tab === "cpu") {
      var area = win.height - header.y - header.height - 30
      chartBonus = Math.max(60, Math.round(area * 0.4) - ringSize - (coreBarsHeight - 40))
      return
    }
    if (tab === "services") {
      var fixed = svcCard.implicitHeight - svcCard.listBoxHeight
      var listH = Math.max(120, Math.floor(flick.height - 32 - fixed))
      if (Math.abs(listH - svcListHeight) >= 1) svcListHeight = listH
      return
    }
    var spare = flick.height - card.implicitHeight - 32
    var charts = tab === "network" || tab === "storage" || tab === "cpu" || tab === "gpu" || tab === "memory"
    if (!charts) return
    var bonus = Math.max(40, Math.floor(chartBonus + spare))
    if (Math.abs(bonus - chartBonus) >= 1) chartBonus = bonus
  }
  function current() {
    return ({ cpu: cpuTab, gpu: gpuCard, memory: memCard, network: netCard,
              storage: diskCard, sensors: sensorCard, services: svcCard })[tab] || null
  }
  Timer { id: relayoutTimer; interval: 60; onTriggered: win.relayout() }
  onTabChanged: relayoutTimer.restart()
  onHeightChanged: relayoutTimer.restart()
  onWidthChanged: relayoutTimer.restart()
  onRingSizeChanged: relayoutTimer.restart()
  onCoreBarsHeightChanged: relayoutTimer.restart()
  onReadyChanged: relayoutTimer.restart()

  FocusScope {
    anchors.fill: parent
    focus: true
    Keys.onPressed: event => {
      // Ctrl+Tab / Ctrl+Shift+Tab and Ctrl+1..8 switch tabs.
      var list = win.tabs.filter(t => t !== "gpu" || win.hasGpu)
      var i = list.indexOf(win.tab)
      if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)) {
        var back = event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier)
        win.setTab(list[(i + (back ? list.length - 1 : 1)) % list.length])
        event.accepted = true
      } else if ((event.modifiers & Qt.ControlModifier) && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
        var n = event.key - Qt.Key_1
        if (n < list.length) { win.setTab(list[n]); event.accepted = true }
      }
    }

    // ------------------------------------------------------------ header
    Item {
      id: header
      x: 20; y: 16
      width: parent.width - 40
      height: tabRow.implicitHeight

      Flow {
        id: tabRow
        width: parent.width - hostText.implicitWidth - 20
        spacing: 6
        Repeater {
          model: win.tabs
          Chip {
            required property string modelData
            visible: modelData !== "gpu" || win.hasGpu
            pal: win.pal
            text: strings.t(modelData)
            selected: win.tab === modelData
            onClicked: win.setTab(modelData)
          }
        }
      }
      PlainText {
        id: hostText
        anchors.right: parent.right
        anchors.verticalCenter: tabRow.verticalCenter
        text: win.s ? win.s.host + " · " + Math.round(win.s.cpu.total) + "% CPU" : ""
        color: win.pal.muted || "gray"
        font.pixelSize: Style.font.caption + 2
        elide: Text.ElideNone
      }
    }

    // Overall CPU, fixed above the scrolling core list.
    Item {
      id: cpuHead
      visible: win.tab === "cpu"
      anchors.top: header.bottom
      anchors.topMargin: 14
      x: 20
      width: parent.width - 40
      height: visible ? cpuCard.height : 0
      CpuCard { id: cpuCard; panel: host; width: parent.width; visible: true }
    }

    // ------------------------------------------------------------- cards
    Flickable {
      id: flick
      visible: win.tab !== "processes"
      anchors.top: win.tab === "cpu" ? cpuHead.bottom : header.bottom
      anchors.topMargin: win.tab === "cpu" ? 10 : 14
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      contentWidth: width
      contentHeight: cardHolder.height + 32
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      Item {
        id: cardHolder
        width: flick.width - 40
        x: (flick.width - width) / 2
        height: win.current() ? win.current().height : 0

        // One card per core, each on its own row, under the fixed overall
        // card.
        Column {
          id: cpuTab
          width: parent.width
          visible: win.tab === "cpu"
          Column {
            id: coreList
            width: parent.width
            spacing: 10
            Repeater {
              model: win.s && win.s.cpu.cores ? win.s.cpu.cores.length : 0
              CoreCard {
                required property int index
                panel: host
                coreIndex: index
                width: coreList.width
              }
            }
          }
        }
        GpuCard { id: gpuCard; panel: host; width: parent.width; visible: win.tab === "gpu" && win.hasGpu; onImplicitHeightChanged: relayoutTimer.restart() }
        MemoryCard { id: memCard; panel: host; width: parent.width; visible: win.tab === "memory"; onImplicitHeightChanged: relayoutTimer.restart() }
        NetworkCard { id: netCard; panel: host; width: parent.width; visible: win.tab === "network"; onImplicitHeightChanged: relayoutTimer.restart() }
        StorageCard { id: diskCard; panel: host; width: parent.width; visible: win.tab === "storage"; onImplicitHeightChanged: relayoutTimer.restart() }
        SensorsCard { id: sensorCard; panel: host; width: parent.width; visible: win.tab === "sensors" }
        ServicesCard { id: svcCard; panel: host; width: parent.width; visible: win.tab === "services"; onImplicitHeightChanged: relayoutTimer.restart() }
      }
    }

    // --------------------------------------------------------- processes
    ProcessTable {
      visible: win.tab === "processes"
      anchors.top: header.bottom
      anchors.topMargin: 14
      anchors.left: parent.left
      anchors.leftMargin: 20
      anchors.right: parent.right
      anchors.rightMargin: 20
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 16
      ctx: host
      active: win.visible && win.tab === "processes"
    }
  }
}
