import QtQuick
import qs.Commons

// A thin horizontal slider. Reports every move while dragging (moved) and
// the final value once on release (committed).
Item {
  id: slider
  property real from: 0
  property real to: 1
  property real stepSize: 0.01
  property real value: 0
  property var pal: ({})
  signal moved(real value)
  signal committed(real value)

  implicitWidth: 160
  implicitHeight: 18

  readonly property real frac: to > from ? Math.max(0, Math.min(1, (value - from) / (to - from))) : 0

  function valueAt(px) {
    var f = Math.max(0, Math.min(1, (px - knob.width / 2) / (width - knob.width)))
    var v = from + f * (to - from)
    return Math.round(v / stepSize) * stepSize
  }

  Rectangle {
    id: track
    anchors.verticalCenter: parent.verticalCenter
    x: knob.width / 2
    width: parent.width - knob.width
    height: 4
    radius: 2
    color: Qt.rgba(1, 1, 1, 0.10)
    Rectangle {
      width: parent.width * slider.frac
      height: parent.height
      radius: parent.radius
      color: slider.pal.accent || "white"
    }
  }

  Rectangle {
    id: knob
    width: 14
    height: 14
    radius: 7
    anchors.verticalCenter: parent.verticalCenter
    x: slider.frac * (slider.width - width)
    color: slider.pal.text || "white"
    scale: mouse.pressed ? 1.15 : mouse.containsMouse ? 1.07 : 1
    Behavior on scale { NumberAnimation { duration: slider.pal.motion === false ? 0 : Style.duration(120); easing.type: Easing.OutCubic } }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    anchors.topMargin: -4
    anchors.bottomMargin: -4
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    preventStealing: true
    onPressed: event => slider.moved(slider.valueAt(event.x))
    onPositionChanged: event => { if (pressed) slider.moved(slider.valueAt(event.x)) }
    onReleased: event => slider.committed(slider.valueAt(event.x))
  }
}
