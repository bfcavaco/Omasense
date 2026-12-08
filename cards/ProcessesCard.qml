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

  // Column the rows are sorted by: "cpu" (the default), "mem" or "name". The numbers sort biggest first: the card shows the top
  // users of that resource. Names sort A to Z, Z to A on a second click,
  // among the busiest processes.
  property string sortKey: "cpu"
  // The memory columns: room for "10.5%" and "[1023 MB]", with a dash
  // between them.
  readonly property int memPctWidth: memMetrics.advanceWidth("10.55%") + 1
  readonly property int memAmountWidth: memMetrics.advanceWidth("[1023 MB]") + 1
  readonly property int memWidth: memPctWidth + 6 + memMetrics.advanceWidth("-") + 6 + memAmountWidth
  FontMetrics { id: memMetrics; font.family: Style.fontFamily; font.pixelSize: Style.font.caption + 2 }
  property bool nameDesc: false
  function sortBy(key) {
    if (key === "name" && sortKey === "name") nameDesc = !nameDesc
    else if (key === "name") nameDesc = false
    sortKey = key
    syncProcs()
  }

  function sortedTop() {
    if (!panel.s) return []
    var procs = panel.s.procs
    var byMem = sortKey === "mem"
    var top = (byMem && procs.topMem && procs.topMem.length ? procs.topMem : procs.top).slice(0, panel.procRows)
    if (sortKey === "name") {
      var dir = nameDesc ? -1 : 1
      top.sort(function(a, b) {
        var x = String(a.name).toLowerCase(), y = String(b.name).toLowerCase()
        if (x < y) return -dir
        if (x > y) return dir
        return a.pid - b.pid
      })
    }
    return top
  }

  function syncProcs() {
    var top = sortedTop()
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

  // Column headings: an icon for what each column holds, clicked to sort
  // by it. Each icon is the one, in the size and colour, of the card that
  // shows that resource; the column in use gets an arrow.
  Item {
    id: procHeader
    width: parent.width
    height: procList.rowHeight - 2
    readonly property real cpuRight: width - procCard.memWidth - 8

    HeaderIcon {
      key: "name"
      glyph: "\u{F0614}"
      tint: procCard.accent
      alignRight: false
      x: 0
      width: parent.width * 0.33
    }
    HeaderIcon {
      key: "cpu"
      glyph: "\u{F0EE0}"
      tint: procCard.pal.blue
      x: parent.width * 0.33 + 8
      width: procHeader.cpuRight - x
    }
    HeaderIcon {
      key: "mem"
      glyph: "\u{F035B}"
      tint: procCard.pal.green
      // Over both memory columns, the share and the amount.
      centred: true
      x: parent.width - procCard.memWidth
      width: procCard.memWidth
    }
  }

  component HeaderIcon: Item {
    id: hi
    property string key: ""
    property string glyph: ""
    property bool alignRight: true
    property bool centred: false
    property color tint: "white"
    readonly property bool active: procCard.sortKey === key
    height: parent ? parent.height : 0

    // The icon sits at the column's edge, or in its middle when centred;
    // the arrow goes on its inner side (left of it when centred), so the
    // icon never moves when the sort changes.
    Item {
      anchors.fill: parent

      PlainText {
        id: hiIcon
        anchors.verticalCenter: parent.verticalCenter
        x: hi.centred ? Math.round((hi.width - width) / 2) : hi.alignRight ? hi.width - width : 0
        text: hi.glyph
        color: hi.tint
        // The size of the cards' own icons (Card.qml).
        font.pixelSize: Style.font.subtitle + 4
        elide: Text.ElideNone
      }
      // Which way the column runs: down for the biggest (or Z) first.
      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        x: hi.alignRight || hi.centred ? hiIcon.x - width - 2 : hiIcon.x + hiIcon.width + 2
        visible: hi.active
        text: hi.key === "name" && !procCard.nameDesc ? "\u{F0360}" : "\u{F035D}"
        color: hi.tint
        font.pixelSize: Style.font.caption + 4
        elide: Text.ElideNone
      }
    }
    MouseArea {
      id: hiMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: procCard.sortBy(hi.key)
    }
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
        anchors.right: memPctText.left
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
      // Share of the machine's RAM, then the amount: "39.2% - [24.6 GB]",
      // in two columns, each lined up on its right edge.
      PlainText {
        id: memPctText
        anchors.right: memDash.left
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        width: procCard.memPctWidth
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideNone
        text: procRow.memPct.toFixed(procRow.memPct < 1 ? 2 : 1) + "%"
        color: panel.pal.muted
        font.pixelSize: Style.font.caption + 2
      }
      PlainText {
        id: memDash
        anchors.right: memText.left
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        text: "-"
        color: panel.pal.muted
        font.pixelSize: Style.font.caption + 2
        elide: Text.ElideNone
      }
      PlainText {
        id: memText
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: procCard.memAmountWidth
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideNone
        text: "[" + Fmt.bytes(procRow.mem) + "]"
        color: panel.pal.muted
        font.pixelSize: Style.font.caption + 2
      }
    }
  }
}
