import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../components"
import "../components/Fmt.js" as Fmt

// One dashboard card, shared by the desktop panel and the window. `panel`
// is whichever of the two hosts it: it provides the sample (s), history (h),
// palette (pal), motion (glideMs, slideMs, dur) and layout (chartBonus,
// procRows, svcRows, cardOn).

Card {
  id: procCard
  property var panel: null
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }
  visible: panel.cardOn("processes")
  pal: panel.pal
  order: 7
  ready: panel.ready
  icon: "\u{F0430}"
  title: strings.t("processes")
  accent: panel.pal.yellow
  headline: panel.s ? strings.t("procCount").arg(panel.s.procs.count) : ""

  // Rows are keyed by pid, so a process that climbs or drops slides to
  // its new place instead of the names swapping under fixed rows.
  readonly property int rowHeight: procList.rowHeight
  ListModel { id: procModel }

  function syncProcs() {
    var top = panel.s ? panel.s.procs.top.slice(0, panel.procRows) : []
    for (var i = 0; i < top.length; i++) {
      var p = top[i]
      var at = -1
      for (var j = i; j < procModel.count; j++) {
        if (procModel.get(j).pid === p.pid) { at = j; break }
      }
      var row = { pid: p.pid, name: String(p.name), cpu: Number(p.cpu) || 0, mem: Number(p.mem) || 0, memPct: Number(p.memPct) || 0 }
      if (at === -1) procModel.insert(i, row)
      else {
        if (at !== i) procModel.move(at, i, 1)
        procModel.set(i, row)
      }
    }
    while (procModel.count > top.length) procModel.remove(procModel.count - 1)
  }

  Connections {
    target: panel.omasense
    function onRevisionChanged() { procCard.syncProcs() }
  }

  Connections {
    target: panel
    function onProcRowsChanged() { procCard.syncProcs() }
  }

  ListView {
    id: procList
    width: parent.width
    readonly property int rowHeight: Math.round((Style.font.caption + 2) * 1.6) + 4
    height: count * rowHeight
    interactive: false
    model: procModel
    clip: false

    move: Transition {
      NumberAnimation { properties: "y"; duration: panel.dur(380); easing.type: Easing.OutExpo }
    }
    moveDisplaced: Transition {
      NumberAnimation { properties: "y"; duration: panel.dur(380); easing.type: Easing.OutExpo }
    }
    displaced: Transition {
      NumberAnimation { properties: "y"; duration: panel.dur(380); easing.type: Easing.OutExpo }
    }
    add: Transition {
      NumberAnimation { property: "opacity"; from: 0; to: 1; duration: panel.dur(220); easing.type: Easing.OutCubic }
      NumberAnimation { property: "x"; from: 10; to: 0; duration: panel.dur(320); easing.type: Easing.OutExpo }
    }
    remove: Transition {
      NumberAnimation { property: "opacity"; to: 0; duration: panel.dur(120) }
    }

    delegate: Item {
      id: procRow
      required property int pid
      required property string name
      required property real cpu
      required property real mem
      required property real memPct
      property real cpuShown: cpu
      Behavior on cpuShown { Glide { span: panel.glideMs } }
      width: procList.width
      height: procList.rowHeight

      PlainText {
        id: procName
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width * 0.33
        text: procRow.name
        color: panel.pal.text
        font.pixelSize: Style.font.caption + 2
      }
      // Bar, percentage and memory each keep their own column: the bar
      // stops short of the percentage, whatever its width.
      MeterBar {
        glideMs: panel.glideMs
        anchors.left: procName.right
        anchors.leftMargin: 8
        anchors.right: cpuText.left
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        height: 4
        value: Math.min(100, procRow.cpu) / 100
        color: Fmt.loadColor(procRow.cpu, panel.pal.yellow, panel.pal.orange, panel.pal.bad)
        trackColor: panel.pal.faint
      }
      PlainText {
        id: cpuText
        anchors.right: memText.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        width: 54
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideNone
        // Small shares of a 12-core machine need the second decimal.
        text: Math.max(0, procRow.cpuShown).toFixed(procRow.cpuShown < 1 ? 2 : 1) + "%"
        color: panel.pal.text
        font.pixelSize: Style.font.caption + 2
        font.bold: true
      }
      PlainText {
        id: memText
        anchors.right: memPctText.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        width: 64
        horizontalAlignment: Text.AlignRight
        text: Fmt.bytes(procRow.mem)
        color: panel.pal.muted
        font.pixelSize: Style.font.caption + 2
      }
      // Share of the machine's RAM.
      PlainText {
        id: memPctText
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 44
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideNone
        text: procRow.memPct.toFixed(procRow.memPct < 1 ? 2 : 1) + "%"
        color: panel.pal.muted
        font.pixelSize: Style.font.caption + 2
      }
    }
  }
}
