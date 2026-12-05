import QtQuick
import qs.Commons

// Thin horizontal meter. An optional secondary segment (cache, for memory)
// sits after the primary one in a dimmer colour.
Item {
  id: bar

  property real value: 0          // 0..1
  property real secondary: 0      // 0..1, drawn after value
  property color color: "white"
  property color secondaryColor: Qt.alpha(color, 0.35)
  property color trackColor: Qt.rgba(1, 1, 1, 0.07)

  implicitHeight: 6

  property real shownValue: Math.max(0, Math.min(1, value))
  property real shownSecondary: Math.max(0, Math.min(1 - shownValue, secondary))
  Behavior on shownValue { NumberAnimation { duration: Style.duration(750); easing.type: Easing.OutExpo } }
  Behavior on shownSecondary { NumberAnimation { duration: Style.duration(750); easing.type: Easing.OutExpo } }

  Rectangle {
    anchors.fill: parent
    radius: height / 2
    color: bar.trackColor
  }
  Rectangle {
    x: bar.width * bar.shownValue - radius
    width: bar.shownSecondary > 0 ? bar.width * bar.shownSecondary + radius : 0
    height: parent.height
    radius: height / 2
    color: bar.secondaryColor
  }
  Rectangle {
    width: Math.max(height, bar.width * bar.shownValue)
    height: parent.height
    radius: height / 2
    color: bar.color
    visible: bar.shownValue > 0.002
    Behavior on color { ColorAnimation { duration: Style.duration(300) } }
  }
}
