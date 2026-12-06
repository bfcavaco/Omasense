import QtQuick
import qs.Commons

// A pill button, used for the refresh cadence and the layout toggles.
Rectangle {
  id: chip
  property string text: ""
  property bool selected: false
  property var pal: ({})
  signal clicked()
  function dur(ms) { return pal.motion === false ? 0 : Style.duration(ms) }

  implicitWidth: label.implicitWidth + 16
  implicitHeight: label.implicitHeight + 8
  radius: height / 2
  color: selected ? Qt.alpha(pal.accent || "white", 0.9)
       : mouse.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.04)
  border.width: 1
  border.color: selected ? "transparent" : Qt.rgba(1, 1, 1, 0.08)
  Behavior on color { ColorAnimation { duration: dur(150); easing.type: Easing.OutCubic } }
  scale: mouse.pressed ? 0.96 : 1
  Behavior on scale { NumberAnimation { duration: dur(120); easing.type: Easing.OutCubic } }

  PlainText {
    id: label
    anchors.centerIn: parent
    text: chip.text
    color: chip.selected ? (chip.pal.background || "black") : (chip.pal.text || "white")
    font.pixelSize: Style.font.caption + 2
    font.bold: chip.selected
    elide: Text.ElideNone
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: chip.clicked()
  }
}
