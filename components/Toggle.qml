import QtQuick
import qs.Commons

// An on/off switch in the theme's accent.
Rectangle {
  id: toggle
  property bool checked: false
  property var pal: ({})
  signal toggled(bool value)

  readonly property int dur: pal.motion === false ? 0 : Style.duration(160)

  implicitWidth: 34
  implicitHeight: 18
  radius: height / 2
  color: checked ? Qt.alpha(pal.accent || "white", 0.9) : Qt.rgba(1, 1, 1, mouse.containsMouse ? 0.14 : 0.08)
  border.width: 1
  border.color: checked ? "transparent" : Qt.rgba(1, 1, 1, 0.10)
  Behavior on color { ColorAnimation { duration: toggle.dur; easing.type: Easing.OutCubic } }

  Rectangle {
    width: parent.height - 6
    height: width
    radius: width / 2
    y: 3
    x: toggle.checked ? toggle.width - width - 3 : 3
    color: toggle.checked ? (toggle.pal.background || "black") : (toggle.pal.text || "white")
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
