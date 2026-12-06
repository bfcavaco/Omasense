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
  id: sensorCard
  property var panel: null
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }
  readonly property var sn: panel.s ? panel.s.sensors : null
  visible: panel.cardOn("sensors") && !!(sn && (sn.fans.length || sn.temps.length || sn.powerW))
  pal: panel.pal
  order: 6
  ready: panel.ready
  icon: "\u{F050F}"
  title: strings.t("sensors")
  accent: panel.pal.red
  // Whole-machine draw: green while near idle, red close to the
  // supply's sustained ceiling.
  readonly property real watts: sn && sn.powerW ? sn.powerW : 0
  property real wattsShown: watts
  Behavior on wattsShown { Glide { span: panel.glideMs } }
  headlineIcon: watts > 0 ? "\u{F0241}" : ""
  headlineIconColor: panel.pal.yellow
  headlineValue: watts > 0 ? wattsShown.toFixed(1) + " W" : ""
  headlineValueColor: watts >= 150 ? panel.pal.red
    : watts >= 100 ? panel.pal.orange
    : watts >= 60 ? panel.pal.yellow
    : panel.pal.green
  headline: watts > 0 ? strings.t("systemPower") : ""

  // Persistent models so rows live across samples and their values can
  // glide; temperatures are keyed by sensor and slide when they reorder.
  ListModel { id: fanModel }

  // Fan speed as a colour, blended smoothly from green through yellow and
  // orange to red as the fan nears its top speed.
  function fanColor(rpm, max) {
    var f = Math.max(0, Math.min(1, max > 0 ? rpm / max : rpm / 5000))
    var stops = [panel.pal.green, panel.pal.yellow, panel.pal.orange, panel.pal.red]
    var seg = f * (stops.length - 1)
    var i = Math.min(stops.length - 2, Math.floor(seg))
    var t = seg - i
    // Theme colours can come as strings; lighter(…, 1) gives a colour.
    var a = Qt.lighter(stops[i], 1), b = Qt.lighter(stops[i + 1], 1)
    return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
  }
  ListModel { id: tempModel }

  function syncSensors() {
    var fans = sn ? sn.fans : []
    for (var i = 0; i < fans.length; i++) {
      var f = { label: String(fans[i].label), rpm: Number(fans[i].rpm) || 0, max: Number(fans[i].max) || 0 }
      if (i < fanModel.count) fanModel.set(i, f)
      else fanModel.append(f)
    }
    while (fanModel.count > fans.length) fanModel.remove(fanModel.count - 1)

    var temps = sn ? sn.temps : []
    for (var k = 0; k < temps.length; k++) {
      var t = temps[k]
      var key = String(t.key || (t.chip + "/" + t.part + "/" + k))
      var at = -1
      for (var j = k; j < tempModel.count; j++) {
        if (tempModel.get(j).key === key) { at = j; break }
      }
      var row = {
        key: key,
        label: strings.t("dev." + t.kind, t.chip) + (t.device ? " " + t.device : "") + (t.part ? " · " + t.part : ""),
        c: Number(t.c) || 0, warn: Number(t.warn) || 80, bad: Number(t.bad) || 95
      }
      if (at === -1) tempModel.insert(k, row)
      else {
        if (at !== k) tempModel.move(at, k, 1)
        tempModel.set(k, row)
      }
    }
    while (tempModel.count > temps.length) tempModel.remove(tempModel.count - 1)
  }

  Connections {
    target: panel.omasense
    function onRevisionChanged() { sensorCard.syncSensors() }
  }

  Repeater {
    model: fanModel

    Column {
      id: fanRow
      required property string label
      required property real rpm
      required property real max
      property real rpmShown: rpm
      Behavior on rpmShown { Glide { span: panel.glideMs } }
      width: parent.width
      spacing: 4

      Item {
        width: parent.width
        height: fanLabel.implicitHeight
        // The glyph's ink is not centred in its text box, so the turn
        // pivots on the middle of the ink, measured from the font.
        TextMetrics {
          id: fanInk
          font.family: Style.fontFamily
          font.pixelSize: Style.font.caption + 2
          text: "\u{F0210}"
        }
        Item {
          id: fanSlot
          anchors.verticalCenter: parent.verticalCenter
          width: Math.ceil(fanInk.tightBoundingRect.width) + 2
          height: fanLabel.implicitHeight
          PlainText {
            id: fanIcon
            // Place the ink's centre on the slot's centre.
            x: fanSlot.width / 2 - (fanInk.tightBoundingRect.x + fanInk.tightBoundingRect.width / 2)
            y: fanSlot.height / 2 - (baselineOffset + fanInk.tightBoundingRect.y + fanInk.tightBoundingRect.height / 2)
            text: "\u{F0210}"
            color: sensorCard.fanColor(fanRow.rpmShown, fanRow.max)
            font.pixelSize: Style.font.caption + 2
            elide: Text.ElideNone
            transform: Rotation {
              id: fanTurn
              origin.x: fanInk.tightBoundingRect.x + fanInk.tightBoundingRect.width / 2
              origin.y: fanIcon.baselineOffset + fanInk.tightBoundingRect.y + fanInk.tightBoundingRect.height / 2
            }
            // A turn a second per 1000 RPM, following the gliding reading
            // so speed changes ease in.
            FrameAnimation {
              running: panel.animate && fanRow.rpmShown > 0 && fanIcon.visible
              onTriggered: fanTurn.angle = (fanTurn.angle + 360 * fanRow.rpmShown / 1000 * frameTime) % 360
            }
          }
        }
        PlainText {
          id: fanLabel
          anchors.left: fanSlot.right
          anchors.leftMargin: 4
          text: fanRow.label
          color: panel.pal.text
          font.pixelSize: Style.font.caption + 2
        }
        PlainText {
          anchors.right: parent.right
          text: Math.round(fanRow.rpmShown) + " RPM"
          color: panel.pal.muted
          font.pixelSize: Style.font.caption + 2
        }
      }
      MeterBar {
        glideMs: panel.glideMs
        width: parent.width
        value: fanRow.max ? fanRow.rpm / fanRow.max : 0
        color: panel.pal.cyan
        trackColor: panel.pal.faint
      }
    }
  }

  ListView {
    id: tempList
    width: parent.width
    // Same rhythm as before: a text line, 4 px of air, 2 px between rows.
    FontMetrics { id: tempFm; font.family: Style.fontFamily; font.pixelSize: Style.font.caption + 2 }
    readonly property int rowHeight: Math.ceil(tempFm.height) + 6
    height: count * rowHeight
    interactive: false
    model: tempModel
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
    }
    remove: Transition {
      NumberAnimation { property: "opacity"; to: 0; duration: panel.dur(120) }
    }

    delegate: Item {
      id: tempItem
      required property string label
      required property real c
      required property real warn
      required property real bad
      property real cShown: c
      Behavior on cShown { Glide { span: panel.glideMs } }
      // Cool, medium, hot and critical, against the chip's own limits
      // (80 / 95 °C when it publishes none); cool is 30 °C below warm.
      readonly property color heat: c >= bad ? panel.pal.bad
                                  : c >= warn ? panel.pal.orange
                                  : c >= warn - 30 ? panel.pal.yellow
                                  : panel.pal.cyan
      width: tempList.width
      height: tempList.rowHeight

      PlainText {
        id: tempIcon
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        text: "\u{F050F}"
        color: tempItem.heat
        font.pixelSize: Style.font.caption + 2
        elide: Text.ElideNone
        Behavior on color { ColorAnimation { duration: panel.dur(600) } }
      }
      PlainText {
        anchors.left: tempIcon.right
        anchors.leftMargin: 4
        anchors.right: tempValue.left
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        // "Ethernet 10G end0 · PHY": the device, then the sensor on it.
        text: tempItem.label
        color: panel.pal.text
        font.pixelSize: Style.font.caption + 2
      }
      PlainText {
        id: tempValue
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: Fmt.temp(tempItem.cShown)
        color: tempItem.heat
        font.pixelSize: Style.font.caption + 2
        font.bold: true
        elide: Text.ElideNone
        Behavior on color { ColorAnimation { duration: panel.dur(600) } }
      }
    }
  }
}
