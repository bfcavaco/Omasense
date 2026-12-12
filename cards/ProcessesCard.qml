import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../components"
import "../components/Fmt.js" as Fmt
import Quickshell.Io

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
  // Kept in the settings (procSort, procSortDesc), so it survives closing
  // the panel and restarting the shell.
  readonly property string sortKey: panel.omasense ? panel.omasense.procSort : "cpu"
  // The memory share and GPU share columns: room for "10.5%" and
  // "100.0%". Measured on the labels' own font, so the widths follow it.
  readonly property int memPctWidth: Math.ceil(memProbe.advanceWidth * 5) + 2
  readonly property int gpuWidth: Math.ceil(memProbe.advanceWidth * 6) + 1
  readonly property int memWidth: memPctWidth + 8 + gpuWidth
  TextMetrics { id: memProbe; font: procHeaderProbe.font; text: "0" }
  PlainText { id: procHeaderProbe; visible: false; text: "0"; font.pixelSize: Style.font.caption + 2 }
  readonly property bool nameDesc: panel.omasense ? panel.omasense.procSortDesc : false
  onSortKeyChanged: syncProcs()
  onNameDescChanged: syncProcs()
  function sortBy(key) {
    if (!panel.omasense) return
    var desc = key === "name" && sortKey === "name" ? !nameDesc : false
    if (desc !== nameDesc) panel.omasense.updateSetting("procSortDesc", desc)
    if (key !== sortKey) panel.omasense.updateSetting("procSort", key)
  }

  // A round terminate button on the left of each of the user's own
  // processes. It asks first, in the heading's place, since the desktop
  // never has the keyboard: the process ends only on a second click.
  // Ending these would end the session (Hyprland) or take the bar and
  // Omasense itself away (the shell): they get no button.
  function protectedProc(name) { return name === "Hyprland" || name === "quickshell" || name === "qs" }
  readonly property int actionSize: 2 * Math.round((procList.rowHeight - 6) / 2)
  readonly property int lead: actionSize + 8
  property var confirm: null        // { pid, name } while asking
  property string status: ""
  property bool statusBad: false
  function askKill(pid, name) { if (protectedProc(name)) return; status = ""; confirm = { pid: pid, name: name }; confirmTimeout.restart() }
  function cancelKill() { confirm = null }
  function sendKill() {
    var c = confirm
    confirm = null
    if (!c || !(c.pid > 1)) return
    // Only if the pid still names the process that was confirmed.
    killer.target = c
    killer.command = ["bash", "-c",
      "[ \"$(cat /proc/$1/comm 2>/dev/null)\" = \"$2\" ] || exit 3; kill -s TERM \"$1\"",
      "omasense-kill", String(c.pid), String(c.name)]
    killer.running = true
  }
  function showStatus(text, bad) { status = text; statusBad = !!bad; statusClear.restart() }
  Timer { id: confirmTimeout; interval: 5000; onTriggered: procCard.confirm = null }
  Timer { id: statusClear; interval: 4000; onTriggered: procCard.status = "" }
  Process {
    id: killer
    property var target: null
    onExited: (code, st) => {
      var t = killer.target
      if (!t) return
      if (code === 0) procCard.showStatus(strings.t("proc.termSent").arg(t.name).arg(t.pid), false)
      else if (code === 3) procCard.showStatus(strings.t("proc.gone").arg(t.name), true)
      else procCard.showStatus(strings.t("proc.failed").arg(t.name), true)
    }
  }

  function sortedTop() {
    if (!panel.s) return []
    var procs = panel.s.procs
    var list = sortKey === "mem" && procs.topMem && procs.topMem.length ? procs.topMem
             : sortKey === "gpu" && procs.topGpu && procs.topGpu.length ? procs.topGpu : procs.top
    var top = list.slice(0, panel.procRows)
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
      var row = { pid: p.pid, name: String(p.name), cpu: Number(p.cpu) || 0, mem: Number(p.mem) || 0, memPct: Number(p.memPct) || 0, mine: !!p.mine,
                  gpu: p.gpu === null || p.gpu === undefined ? -1 : Number(p.gpu) || 0 }
      if (at === -1) procModel.insert(i, row)
      else {
        if (at !== i) procModel.move(at, i, 1)
        procModel.set(i, row)
      }
    }
    while (procModel.count > top.length) procModel.remove(procModel.count - 1)
    // What the rows leave out: how many processes, and their memory.
    var procs = panel.s ? panel.s.procs : null
    var shownMem = 0
    for (var k = 0; k < top.length; k++) shownMem += Number(top[k].mem) || 0
    restCount = procs ? Math.max(0, procs.count - top.length) : 0
    restMem = procs && procs.rssTotal ? Math.max(0, procs.rssTotal - shownMem) : 0
  }
  property int restCount: 0
  property real restMem: 0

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
  // shows that resource; the column in use gets an arrow. A question to
  // terminate a process, or what came of it, slides in over them, quick
  // and eased, and the headings slide away.
  readonly property bool prompting: !!confirm || status !== ""
  property real promptShown: prompting ? 1 : 0
  Behavior on promptShown { NumberAnimation { duration: panel.dur(procCard.prompting ? 200 : 150); easing.type: Easing.OutCubic } }
  // What the prompt says, kept while it slides away.
  property var shownConfirm: null
  property string shownStatus: ""
  property bool shownBad: false
  onConfirmChanged: if (confirm) { shownConfirm = confirm; shownStatus = "" } else if (status === "") shownStatus = ""
  onStatusChanged: if (status !== "") { shownConfirm = null; shownStatus = status; shownBad = statusBad }

  Item {
    id: procHeader
    width: parent.width
    height: procList.rowHeight - 2
    readonly property real cpuRight: width - procCard.memWidth - 8
    readonly property real slide: 28

    Item {
      id: headIcons
      width: parent.width
      height: parent.height
      x: -procHeader.slide * procCard.promptShown
      opacity: 1 - procCard.promptShown
      visible: opacity > 0

      HeaderIcon {
        key: "name"
        glyph: "\u{F0614}"
        tint: procCard.accent
        alignRight: false
        x: procCard.lead
        width: parent.width * 0.33 - procCard.lead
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
        x: parent.width - procCard.memWidth
        width: procCard.memPctWidth
      }
      // The GPU card's icon and colour, over each process's GPU share.
      HeaderIcon {
        key: "gpu"
        glyph: "\u{F08AE}"
        tint: procCard.pal.magenta
        x: parent.width - procCard.gpuWidth
        width: procCard.gpuWidth
      }
    }

    Item {
      id: procPrompt
      width: parent.width
      height: parent.height
      x: procHeader.slide * (1 - procCard.promptShown)
      opacity: procCard.promptShown
      visible: opacity > 0

      PlainText {
        anchors.left: parent.left
        anchors.right: procCard.shownConfirm ? promptButtons.left : parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: procCard.shownConfirm ? strings.t("proc.confirmTermShort").arg(procCard.shownConfirm.name) : procCard.shownStatus
        color: procCard.shownConfirm ? panel.pal.text : procCard.shownBad ? panel.pal.bad : panel.pal.muted
        font.pixelSize: Style.font.caption + 2
        font.bold: !!procCard.shownConfirm
      }
      // Both buttons the same height, their labels in capitals.
      Row {
        id: promptButtons
        visible: !!procCard.shownConfirm
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6
        // The heading's height, made even.
        readonly property real chipHeight: 2 * Math.round(procHeader.height / 2)
        Chip {
          id: cancelChip
          height: promptButtons.chipHeight
          // Capitals centred on their ink, 10 px tall: an even height in
          // an even chip, so the room above and below is the same (as the
          // CLOSE button on the overview card).
          inkCentred: true
          pixelSize: Style.font.caption + 3
          pal: panel.pal
          text: strings.t("proc.cancel").toUpperCase()
          onClicked: procCard.cancelKill()
        }
        Chip {
          id: termChip
          height: promptButtons.chipHeight
          // Capitals centred on their ink, 10 px tall: an even height in
          // an even chip, so the room above and below is the same (as the
          // CLOSE button on the overview card).
          inkCentred: true
          pixelSize: Style.font.caption + 3
          pal: panel.pal
          tint: panel.pal.red
          text: "\u{F01B4} " + strings.t("proc.terminate").toUpperCase()
          onClicked: procCard.sendKill()
        }
      }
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

  // The kernel first, apart from the processes: its share of the CPU
  // (time in system calls and interrupts, the CPU card's Kernel figure) and
  // the memory it keeps for itself. Not a process, so it has its own colour,
  // no button, no GPU figure, and a line under it.
  Item {
    id: kernelRow
    readonly property color tint: panel.pal.cyan
    readonly property real cpu: panel.s && panel.s.cpu.split ? Number(panel.s.cpu.split.system) || 0 : 0
    readonly property real memPct: panel.s && panel.s.mem.total ? (Number(panel.s.mem.kernel) || 0) / panel.s.mem.total * 100 : 0
    property real cpuShown: cpu
    Behavior on cpuShown { Glide { span: panel.glideMs } }
    property real memShown: memPct
    Behavior on memShown { Glide { span: panel.glideMs } }
    visible: !!(panel.s && panel.s.mem.kernel !== undefined)
    width: parent.width
    height: procList.rowHeight

    PlainText {
      id: kernelName
      x: procCard.lead
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width * 0.33 - procCard.lead
      text: strings.t("proc.kernel")
      color: kernelRow.tint
      font.pixelSize: Style.font.caption + 2
      font.italic: true
    }
    MeterBar {
      glideMs: panel.glideMs
      anchors.left: kernelName.right
      anchors.leftMargin: 8
      anchors.right: kernelCpu.left
      anchors.rightMargin: 10
      anchors.verticalCenter: parent.verticalCenter
      height: 4
      value: Math.min(100, kernelRow.cpu) / 100
      color: kernelRow.tint
      trackColor: panel.pal.faint
    }
    PlainText {
      id: kernelCpu
      anchors.right: kernelMem.left
      anchors.rightMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      width: 54
      horizontalAlignment: Text.AlignRight
      elide: Text.ElideNone
      text: Math.max(0, kernelRow.cpuShown).toFixed(kernelRow.cpuShown < 1 ? 2 : 1) + "%"
      color: kernelRow.tint
      font.pixelSize: Style.font.caption + 2
      font.bold: true
    }
    PlainText {
      id: kernelMem
      anchors.right: kernelGpu.left
      anchors.rightMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      width: procCard.memPctWidth
      horizontalAlignment: Text.AlignRight
      elide: Text.ElideNone
      text: Math.max(0, kernelRow.memShown).toFixed(kernelRow.memShown < 1 ? 2 : 1) + "%"
      color: kernelRow.tint
      font.pixelSize: Style.font.caption + 2
    }
    PlainText {
      id: kernelGpu
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: procCard.gpuWidth
      horizontalAlignment: Text.AlignRight
      elide: Text.ElideNone
      text: "—"
      color: panel.pal.muted
      font.pixelSize: Style.font.caption + 2
    }
  }
  // The line between the kernel and the processes.
  // The card's row spacing on either side of it.
  Rectangle {
    visible: kernelRow.visible
    width: parent.width
    height: 1
    color: panel.pal.faint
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
      required property bool mine
      required property real gpu
      property real cpuShown: cpu
      Behavior on cpuShown { Glide { span: panel.glideMs } }
      // The GPU share glides the same way; a process without counters
      // (-1, shown as a dash) has nothing to glide from or to.
      property real gpuShown: Math.max(0, gpu)
      Behavior on gpuShown { Glide { span: panel.glideMs } }
      width: procList.width
      height: procList.rowHeight

      RoundButton {
        visible: procRow.mine && !procCard.protectedProc(procRow.name)
        anchors.verticalCenter: parent.verticalCenter
        width: procCard.actionSize; height: width
        glyph: "\u{F01B4}"
        tint: panel.pal.red
        fontPx: Style.font.caption + 1
        // The row asked about stands out while the question is showing.
        border.width: procCard.confirm && procCard.confirm.pid === procRow.pid ? 2 : 1
        onClicked: procCard.askKill(procRow.pid, procRow.name)
      }
      PlainText {
        id: procName
        x: procCard.lead
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width * 0.33 - procCard.lead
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
      // Share of the machine's RAM, then of the GPU, in two columns,
      // each lined up on its right edge.
      PlainText {
        id: memPctText
        anchors.right: memText.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        width: procCard.memPctWidth
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideNone
        text: procRow.memPct.toFixed(procRow.memPct < 1 ? 2 : 1) + "%"
        color: panel.pal.muted
        font.pixelSize: Style.font.caption + 2
      }
      // Share of the GPU, where the driver counts it per process; a dash
      // for processes it has no counters for.
      PlainText {
        id: memText
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: procCard.gpuWidth
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideNone
        text: procRow.gpu < 0 ? "—" : Math.max(0, procRow.gpuShown).toFixed(procRow.gpuShown < 1 ? 2 : 1) + "%"
        color: procRow.gpu > 0 ? panel.pal.magenta : panel.pal.muted
        font.pixelSize: Style.font.caption + 2
      }
    }
  }

  // The processes that do not fit, and the memory they hold together.
  PlainText {
    width: parent.width
    visible: procCard.restCount > 0 && procCard.restMem > 0
    text: strings.t("procMore").arg(procCard.restCount).arg(Fmt.bytes(procCard.restMem))
    color: panel.pal.muted
    font.pixelSize: Style.font.caption + 2
  }
}
