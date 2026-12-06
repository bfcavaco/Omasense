import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "components"
import "components/Fmt.js" as Fmt

// Every process in a sortable, searchable table. The user's own processes
// can be asked to stop (SIGTERM) or stopped outright (SIGKILL), after a
// confirmation, and paused (SIGSTOP) and resumed (SIGCONT); other users'
// and the system's processes are shown only.
Item {
  id: table

  property var ctx: null
  property bool active: false

  readonly property var pal: ctx ? ctx.pal : ({})
  readonly property var omasense: ctx ? ctx.omasense : null

  property var rows: []
  property string query: ""
  property bool onlyMine: false
  property string sortKey: "cpu"
  property bool sortDesc: true
  property int selectedPid: -1
  // { pid, name, signal } while a confirmation is showing.
  property var confirm: null
  property string status: ""
  property bool statusBad: false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ------------------------------------------------------------- data

  Process {
    id: lister
    running: table.active && !!table.omasense
    command: ["python3", "-I", (table.omasense ? table.omasense.pluginDir : "") + "/collector.py",
              "procs", String(table.omasense ? Math.max(1, Math.min(2, table.omasense.interval)) : 2)]
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: data => {
        var d
        try { d = JSON.parse(data) } catch (e) { return }
        if (d && Array.isArray(d.procs)) table.rows = d.procs
      }
    }
  }

  readonly property var view: {
    var q = query.trim().toLowerCase()
    var list = rows.filter(function(r) {
      if (onlyMine && !r.mine) return false
      if (!q) return true
      return String(r.pid).indexOf(q) === 0 || r.name.toLowerCase().indexOf(q) !== -1
          || r.user.toLowerCase().indexOf(q) !== -1 || r.cmd.toLowerCase().indexOf(q) !== -1
    })
    var key = sortKey, dir = sortDesc ? -1 : 1
    list.sort(function(a, b) {
      var x = a[key], y = b[key]
      if (typeof x === "string") { x = x.toLowerCase(); y = y.toLowerCase() }
      if (x < y) return -dir
      if (x > y) return dir
      return a.pid - b.pid
    })
    return list
  }

  function find(pid) {
    for (var i = 0; i < rows.length; i++) if (rows[i].pid === pid) return rows[i]
    return null
  }
  readonly property var selected: { rows; return selectedPid > 0 ? find(selectedPid) : null }

  function sortBy(key) {
    if (sortKey === key) sortDesc = !sortDesc
    else { sortKey = key; sortDesc = key !== "name" && key !== "user" && key !== "pid" && key !== "state" }
  }

  // ------------------------------------------------------------ signals

  // Pausing these would freeze the screen (Hyprland) or this very window
  // and its Resume button (the shell, and the collectors feeding it).
  function protectedFromPause(r) {
    return r.name === "Hyprland" || r.name === "quickshell" || r.name === "qs"
        || r.cmd.indexOf("omarchy/shell") !== -1 || r.cmd.indexOf("/collector.py") !== -1
  }
  readonly property int pausedCount: {
    var n = 0
    for (var i = 0; i < rows.length; i++) if (rows[i].mine && rows[i].state === "T") n++
    return n
  }

  function ask(signal) {
    var r = selected
    if (!r || !r.mine) return
    status = ""
    confirm = { pid: r.pid, name: r.name, signal: signal }
  }

  // Every signal is confirmed first, pause and resume included.
  function togglePause() {
    var r = selected
    if (!r || !r.mine) return
    if (r.state !== "T" && protectedFromPause(r)) {
      setStatus(strings.t("proc.protected").arg(r.name), true)
      return
    }
    ask(r.state === "T" ? "CONT" : "STOP")
  }

  function send() {
    var c = confirm
    confirm = null
    if (!c) return
    // The pid must still be the same process the user confirmed.
    var r = find(c.pid)
    if (!r || r.name !== c.name || !r.mine || !(c.pid > 1)) {
      setStatus(strings.t("proc.gone").arg(c.name), true)
      return
    }
    // A paused process holds SIGTERM until it runs again, so a terminate
    // on one is followed by a resume.
    c.wasPaused = r.state === "T"
    killer.target = c
    killer.command = ["kill", "-s", c.signal, String(c.pid)]
    killer.running = true
  }

  function markState(pid, state) {
    var next = rows.map(function(r) {
      if (r.pid !== pid) return r
      var c = {}
      for (var k in r) c[k] = r[k]
      c.state = state
      return c
    })
    rows = next
  }

  Process { id: resumer }

  function setStatus(text, bad) {
    status = text
    statusBad = !!bad
    statusClear.restart()
  }

  Process {
    id: killer
    property var target: null
    stderr: StdioCollector { id: killErr }
    onExited: (code, st) => {
      var t = killer.target
      if (!t) return
      if (code === 0) {
        if (t.signal === "TERM" && t.wasPaused) {
          resumer.command = ["kill", "-s", "CONT", String(t.pid)]
          resumer.running = true
        }
        // Show the new state at once rather than at the next listing.
        if (t.signal === "STOP" || t.signal === "CONT") table.markState(t.pid, t.signal === "STOP" ? "T" : "S")
        var done = { KILL: "proc.killed", TERM: "proc.termSent", STOP: "proc.paused", CONT: "proc.resumed" }
        table.setStatus(strings.t(done[t.signal]).arg(t.name).arg(t.pid), false)
        if (t.signal === "TERM") { stillCheck.target = t; stillCheck.restart() }
      } else {
        table.setStatus(strings.t("proc.failed").arg(t.name) + (killErr.text ? " — " + killErr.text.trim().slice(0, 120) : ""), true)
      }
    }
  }

  // A process that ignores SIGTERM is still listed a few seconds later.
  Timer {
    id: stillCheck
    property var target: null
    interval: 3000
    onTriggered: {
      var r = table.find(target.pid)
      if (r && r.name === target.name)
        table.setStatus(strings.t("proc.stillRunning").arg(target.name), true)
    }
  }
  Timer { id: statusClear; interval: 8000; onTriggered: table.status = "" }

  // ------------------------------------------------------------ keyboard

  Keys.onPressed: event => {
    if (event.key === Qt.Key_Escape && table.confirm) {
      table.confirm = null; event.accepted = true
    } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && table.confirm) {
      table.send(); event.accepted = true
    } else if (event.key === Qt.Key_P && !(event.modifiers & Qt.ControlModifier)) {
      table.togglePause(); event.accepted = true
    } else if (event.key === Qt.Key_Delete) {
      table.ask(event.modifiers & Qt.ShiftModifier ? "KILL" : "TERM"); event.accepted = true
    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
      var v = table.view, i = -1
      for (var k = 0; k < v.length; k++) if (v[k].pid === table.selectedPid) { i = k; break }
      i = Math.max(0, Math.min(v.length - 1, i + (event.key === Qt.Key_Down ? 1 : -1)))
      if (v.length) { table.selectedPid = v[i].pid; list.positionViewAtIndex(i, ListView.Contain) }
      event.accepted = true
    } else if ((event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier)) || event.key === Qt.Key_Slash) {
      search.forceActiveFocus(); event.accepted = true
    }
  }
  onActiveChanged: if (active) forceActiveFocus()
  Component.onCompleted: if (active) forceActiveFocus()

  // ------------------------------------------------------------ toolbar

  readonly property int fontPx: Style.font.caption + 2
  readonly property int rowH: Math.round(fontPx * 1.9)
  // Column widths after the name, which takes the rest.
  readonly property var cols: [
    { key: "pid", w: 72 }, { key: "user", w: 110 }, { key: "cpu", w: 72 },
    { key: "mem", w: 84 }, { key: "memPct", w: 64 }, { key: "threads", w: 72 }, { key: "state", w: 76 }
  ]
  // The row's own buttons (pause or resume, terminate) on the left.
  readonly property int actionsW: Math.round(rowH * 2.1)
  readonly property int fixedW: actionsW + 72 + 110 + 72 + 84 + 64 + 72 + 76

  Row {
    id: toolbar
    width: parent.width
    spacing: 14

    Rectangle {
      id: searchBox
      width: Math.min(360, parent.width * 0.45)
      height: search.implicitHeight + 12
      radius: height / 2
      color: Qt.rgba(1, 1, 1, search.activeFocus ? 0.10 : 0.06)
      border.width: 1
      border.color: search.activeFocus ? Qt.alpha(table.pal.accent || "white", 0.7) : Qt.rgba(1, 1, 1, 0.10)

      PlainText {
        id: searchIcon
        x: 12
        anchors.verticalCenter: parent.verticalCenter
        text: "\u{F0349}"
        color: table.pal.muted || "gray"
        font.pixelSize: table.fontPx + 2
        elide: Text.ElideNone
      }
      TextInput {
        id: search
        anchors.left: searchIcon.right
        anchors.leftMargin: 8
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        color: table.pal.text || "white"
        selectionColor: Qt.alpha(table.pal.accent || "white", 0.5)
        font.family: Style.fontFamily
        font.pixelSize: table.fontPx + 1
        clip: true
        onTextChanged: table.query = text
        Keys.onEscapePressed: { if (text.length) text = ""; else table.forceActiveFocus() }
        Keys.onDownPressed: table.forceActiveFocus()
        PlainText {
          visible: !search.text.length
          text: strings.t("proc.search")
          color: table.pal.muted || "gray"
          font.pixelSize: table.fontPx + 1
        }
      }
    }

    Row {
      anchors.verticalCenter: parent.verticalCenter
      spacing: 8
      Toggle {
        anchors.verticalCenter: parent.verticalCenter
        pal: table.pal
        checked: table.onlyMine
        onToggled: v => table.onlyMine = v
      }
      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        text: strings.t("proc.onlyMine")
        color: table.pal.text || "white"
        font.pixelSize: table.fontPx
        elide: Text.ElideNone
      }
    }
  }
  PlainText {
    anchors.right: parent.right
    anchors.verticalCenter: toolbar.verticalCenter
    text: strings.t("proc.count").arg(table.view.length).arg(table.rows.length)
        + (table.pausedCount ? " · " + strings.t("proc.pausedCount").arg(table.pausedCount) : "")
    color: table.pal.muted || "gray"
    font.pixelSize: table.fontPx
    elide: Text.ElideNone
  }

  // ------------------------------------------------------------- table

  Rectangle {
    id: frame
    anchors.top: toolbar.bottom
    anchors.topMargin: 12
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: footer.top
    anchors.bottomMargin: 10
    radius: table.pal.radius || 16
    color: table.pal.card || Qt.rgba(0, 0, 0, 0.4)
    border.width: 1
    border.color: table.pal.cardBorder || Qt.rgba(1, 1, 1, 0.08)
    clip: true

    // Header: click a column to sort by it, again to reverse.
    Item {
      id: head
      x: 14; y: 8
      width: parent.width - 28
      height: table.rowH

      Row {
        anchors.fill: parent
        Item { width: table.actionsW; height: 1 }
        HeaderCell { width: head.width - table.fixedW; key: "name"; label: strings.t("col.name"); alignRight: false }
        Repeater {
          model: table.cols
          HeaderCell {
            required property var modelData
            width: modelData.w
            key: modelData.key
            label: strings.t("col." + modelData.key)
            alignRight: modelData.key !== "user" && modelData.key !== "state"
          }
        }
      }
      Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: table.pal.faint || Qt.rgba(1, 1, 1, 0.08) }
    }

    ListView {
      id: list
      anchors.top: head.bottom
      anchors.topMargin: 2
      anchors.left: parent.left
      anchors.leftMargin: 14
      anchors.right: parent.right
      anchors.rightMargin: 14
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 8
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      model: table.view
      reuseItems: true

      delegate: Rectangle {
        id: rowItem
        required property var modelData
        required property int index
        readonly property bool sel: modelData.pid === table.selectedPid
        width: list.width
        height: table.rowH
        radius: 6
        color: sel ? Qt.alpha(table.pal.accent || "white", 0.22)
             : rowMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.05)
             : index % 2 ? Qt.rgba(1, 1, 1, 0.02) : "transparent"
        readonly property color fg: modelData.mine ? (table.pal.text || "white") : (table.pal.muted || "gray")

        Row {
          anchors.fill: parent
          Item { width: table.actionsW; height: 1 }
          Cell { width: rowItem.width - table.fixedW; text: rowItem.modelData.name; color: rowItem.fg; alignRight: false; bold: rowItem.sel }
          Cell { width: 72; text: String(rowItem.modelData.pid); color: table.pal.muted || "gray" }
          Cell { width: 110; text: rowItem.modelData.user; color: rowItem.fg; alignRight: false; leftPad: 14 }
          Cell {
            width: 72
            text: rowItem.modelData.cpu.toFixed(rowItem.modelData.cpu < 1 ? 2 : 1) + "%"
            color: Fmt.loadColor(rowItem.modelData.cpu * 4, rowItem.fg, table.pal.orange || "orange", table.pal.bad || "red")
          }
          Cell { width: 84; text: Fmt.bytes(rowItem.modelData.mem); color: rowItem.fg }
          Cell { width: 64; text: rowItem.modelData.memPct.toFixed(1) + "%"; color: table.pal.muted || "gray" }
          Cell { width: 72; text: String(rowItem.modelData.threads); color: table.pal.muted || "gray" }
          Cell {
            width: 76
            readonly property bool paused: rowItem.modelData.state === "T"
            text: paused ? "\u{F03E4} " + strings.t("proc.pausedState") : rowItem.modelData.state
            color: paused ? (table.pal.warn || "orange") : (table.pal.muted || "gray")
            bold: paused
            alignRight: false
            leftPad: 16
          }
        }

        MouseArea {
          id: rowMouse
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton
          onClicked: { table.selectedPid = rowItem.modelData.pid; table.confirm = null; table.forceActiveFocus() }
          onDoubleClicked: { table.selectedPid = rowItem.modelData.pid; table.ask("TERM") }
        }

        // Pause or resume, and terminate, for the user's own processes;
        // both select the row and ask for confirmation first.
        Row {
          visible: rowItem.modelData.mine
          x: 2
          anchors.verticalCenter: parent.verticalCenter
          spacing: 4
          RoundAction {
            readonly property bool paused: rowItem.modelData.state === "T"
            enabled: paused || !table.protectedFromPause(rowItem.modelData)
            glyph: paused ? "\u{F040A}" : "\u{F03E4}"
            nudgeX: paused ? 0 : -1
            tint: table.pal.yellow || "yellow"
            tip: strings.t(paused ? "proc.resume" : "proc.pause")
            onClicked: { table.selectedPid = rowItem.modelData.pid; table.togglePause() }
          }
          RoundAction {
            glyph: "\u{F01B4}"
            tint: table.pal.red || "red"
            tip: strings.t("proc.terminate")
            onClicked: { table.selectedPid = rowItem.modelData.pid; table.ask("TERM") }
          }
        }
      }

      // A thin scroll indicator.
      Rectangle {
        visible: list.contentHeight > list.height
        anchors.right: parent.right
        width: 3
        radius: 1.5
        color: Qt.rgba(1, 1, 1, 0.18)
        y: list.visibleArea.yPosition * list.height
        height: Math.max(20, list.visibleArea.heightRatio * list.height)
      }
    }
  }

  // ------------------------------------------------------------ footer

  Item {
    id: footer
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: 34

    // The selected process and what can be done with it.
    Row {
      id: actions
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: 6
      visible: !table.confirm
      Chip {
        readonly property bool paused: !!(table.selected && table.selected.state === "T")
        pal: table.pal
        enabled: !!(table.selected && table.selected.mine && (paused || !table.protectedFromPause(table.selected)))
        opacity: enabled ? 1 : 0.4
        text: paused ? "\u{F040A} " + strings.t("proc.resume") : "\u{F03E4} " + strings.t("proc.pause")
        onClicked: table.togglePause()
      }
      Chip {
        pal: table.pal
        enabled: !!(table.selected && table.selected.mine)
        opacity: enabled ? 1 : 0.4
        text: "\u{F01B4} " + strings.t("proc.terminate")
        onClicked: table.ask("TERM")
      }
      Chip {
        pal: table.pal
        enabled: !!(table.selected && table.selected.mine)
        opacity: enabled ? 1 : 0.4
        text: "\u{F0029} " + strings.t("proc.force")
        onClicked: table.ask("KILL")
      }
    }
    PlainText {
      anchors.left: parent.left
      anchors.right: actions.left
      anchors.rightMargin: 14
      anchors.verticalCenter: parent.verticalCenter
      visible: !table.confirm
      text: table.status ? table.status
          : table.selected ? (table.selected.mine ? table.selected.cmd : strings.t("proc.notYours").arg(table.selected.user) + " — " + table.selected.cmd)
          : strings.t("proc.hint")
      color: table.status ? (table.statusBad ? (table.pal.bad || "red") : (table.pal.green || "green")) : (table.pal.muted || "gray")
      font.pixelSize: table.fontPx
    }

    // Confirmation, in place of the actions.
    Row {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: 10
      visible: !!table.confirm
      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        text: table.confirm
          ? strings.t({ KILL: "proc.confirmKill", TERM: "proc.confirmTerm", STOP: "proc.confirmStop", CONT: "proc.confirmCont" }[table.confirm.signal])
              .arg(table.confirm.name).arg(table.confirm.pid)
          : ""
        color: table.pal.text || "white"
        font.pixelSize: table.fontPx
        font.bold: true
        elide: Text.ElideNone
      }
      Chip {
        pal: table.pal
        text: strings.t("proc.cancel")
        onClicked: table.confirm = null
      }
      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: goLabel.implicitWidth + 20
        height: goLabel.implicitHeight + 8
        radius: height / 2
        readonly property color base: table.confirm && (table.confirm.signal === "STOP" || table.confirm.signal === "CONT")
          ? (table.pal.warn || "orange") : (table.pal.bad || "red")
        color: goMouse.containsMouse ? Qt.lighter(base, 1.15) : base
        PlainText {
          id: goLabel
          anchors.centerIn: parent
          text: !table.confirm ? ""
              : strings.t({ KILL: "proc.force", TERM: "proc.terminate", STOP: "proc.pause", CONT: "proc.resume" }[table.confirm.signal])
          color: table.pal.background || "black"
          font.pixelSize: table.fontPx
          font.bold: true
          elide: Text.ElideNone
        }
        MouseArea {
          id: goMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: table.send()
        }
      }
    }
  }

  // -------------------------------------------------------- small parts

  component Cell: PlainText {
    property bool alignRight: true
    property bool bold: false
    property int leftPad: 0
    height: table.rowH
    verticalAlignment: Text.AlignVCenter
    horizontalAlignment: alignRight ? Text.AlignRight : Text.AlignLeft
    leftPadding: leftPad
    rightPadding: alignRight ? 4 : 8
    font.pixelSize: table.fontPx
    font.bold: bold
  }

  // A small round button tinted with its colour, its icon's ink centred
  // (the glyph's box is not), the same way the chips centre theirs.
  component RoundAction: Rectangle {
    id: ra
    property string glyph: ""
    property color tint: "white"
    property string tip: ""
    // Pixels to move the icon by, where the font's measured ink and what it
    // draws differ (the pause bars land a pixel to the right).
    property int nudgeX: 0
    signal clicked()
    // An even size, so the even-sized icons can sit exactly in the middle.
    width: 2 * Math.round((table.rowH - 6) / 2); height: width; radius: width / 2
    // Translucent, like the rest of Omasense: the colour shows through the
    // card, stronger on hover, and the icon takes it in full.
    opacity: enabled ? 1 : 0.35
    color: Qt.alpha(tint, raMouse.containsMouse && enabled ? 0.42 : 0.22)
    border.width: 1
    border.color: Qt.alpha(tint, 0.35)
    TextMetrics { id: raInk; font: raLabel.font; text: ra.glyph }
    PlainText {
      id: raLabel
      x: Math.round(ra.width / 2 - (raInk.tightBoundingRect.x + raInk.tightBoundingRect.width / 2)) + ra.nudgeX
      y: Math.round(ra.height / 2 - (baselineOffset + raInk.tightBoundingRect.y + raInk.tightBoundingRect.height / 2))
      // Placed exactly where measured: native rendering snaps glyphs to
      // the pixel grid, which leaves them a pixel off centre.
      renderType: Text.QtRendering
      text: ra.glyph
      color: ra.tint
      font.pixelSize: table.fontPx - 1
      font.bold: true
      elide: Text.ElideNone
    }
    MouseArea {
      id: raMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: ra.enabled
      cursorShape: Qt.PointingHandCursor
      onClicked: ra.clicked()
    }
  }

  component HeaderCell: Item {
    id: hc
    property string key: ""
    property string label: ""
    property bool alignRight: true
    height: table.rowH
    PlainText {
      anchors.fill: parent
      verticalAlignment: Text.AlignVCenter
      horizontalAlignment: hc.alignRight ? Text.AlignRight : Text.AlignLeft
      leftPadding: hc.key === "user" ? 14 : hc.key === "state" ? 16 : 0
      rightPadding: hc.alignRight ? 4 : 8
      text: hc.label + (table.sortKey === hc.key ? (table.sortDesc ? " \u{F0045}" : " \u{F005D}") : "")
      color: table.sortKey === hc.key ? (table.pal.text || "white") : (table.pal.muted || "gray")
      font.pixelSize: table.fontPx
      font.bold: table.sortKey === hc.key
    }
    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: table.sortBy(hc.key)
    }
  }
}
