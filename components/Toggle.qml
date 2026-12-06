import QtQuick
import qs.Commons

// An on/off switch: green when on, grey when off.
Rectangle {
  id: toggle
  property bool checked: false
  property var pal: ({})
  signal toggled(bool value)

  readonly property int dur: pal.motion === false ? 0 : Style.duration(160)

  implicitWidth: 34
  implicitHeight: 18
  radius: height / 2
  // On: a translucent wash of green with its border, like the process
  // table's buttons, and a green knob. Off: grey track, grey knob.
  readonly property color onColor: pal.green || "#9ece6a"
  color: checked ? Qt.alpha(onColor, mouse.containsMouse ? 0.42 : 0.28)
       : Qt.rgba(1, 1, 1, mouse.containsMouse ? 0.14 : 0.08)
  border.width: 1
  border.color: checked ? Qt.alpha(onColor, 0.45) : Qt.rgba(1, 1, 1, 0.10)
  Behavior on color { ColorAnimation { duration: toggle.dur; easing.type: Easing.OutCubic } }

  Rectangle {
    width: parent.height - 6
    height: width
    radius: width / 2
    y: 3
    x: toggle.checked ? toggle.width - width - 3 : 3
    color: toggle.checked ? toggle.onColor : (toggle.pal.muted || "gray")
    Behavior on color { ColorAnimation { duration: toggle.dur; easing.type: Easing.OutCubic } }
    Behavior on x { NumberAnimation { duration: toggle.dur; easing.type: Easing.OutCubic } }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    anchors.margins: -4
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: toggle.toggled(!toggle.checked)
  }
}
