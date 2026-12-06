import QtQuick
import qs.Commons

// A pill button, used for the refresh cadence and the layout toggles.
Rectangle {
  id: chip
  property string text: ""
  property bool selected: false
  // A colour to tint the chip with instead of the selected fill: a
  // translucent wash of it, stronger on hover, and the label in full.
  property color tint: "transparent"
  readonly property bool tinted: tint.a > 0
  property var pal: ({})
  signal clicked()
  function dur(ms) { return pal.motion === false ? 0 : Style.duration(ms) }

  implicitWidth: label.implicitWidth + 16
  implicitHeight: label.implicitHeight + 8
  radius: height / 2
  color: tinted ? Qt.alpha(tint, mouse.containsMouse ? 0.42 : 0.22)
       : selected ? Qt.alpha(pal.accent || "white", 0.9)
       : mouse.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.04)
  border.width: 1
  border.color: tinted ? Qt.alpha(tint, 0.35) : selected ? "transparent" : Qt.rgba(1, 1, 1, 0.08)
  Behavior on color { ColorAnimation { duration: dur(150); easing.type: Easing.OutCubic } }
  scale: mouse.pressed ? 0.96 : 1
  Behavior on scale { NumberAnimation { duration: dur(120); easing.type: Easing.OutCubic } }

  // A lone icon glyph sits high in its text box (icon fonts put the ink
  // above the text's centre), so an icon-only chip centres the ink itself.
  readonly property bool iconOnly: text.length > 0 && text.length <= 2 && text.charCodeAt(0) >= 0xD800
  TextMetrics {
    id: ink
    font: label.font
    text: chip.text
  }

  PlainText {
    id: label
    anchors.horizontalCenter: chip.iconOnly ? undefined : parent.horizontalCenter
    anchors.verticalCenter: chip.iconOnly ? undefined : parent.verticalCenter
    x: chip.iconOnly ? Math.round(chip.width / 2 - (ink.tightBoundingRect.x + ink.tightBoundingRect.width / 2)) : 0
    y: chip.iconOnly ? Math.round(chip.height / 2 - (baselineOffset + ink.tightBoundingRect.y + ink.tightBoundingRect.height / 2)) : 0
    text: chip.text
    color: chip.tinted ? chip.tint : chip.selected ? (chip.pal.background || "black") : (chip.pal.text || "white")
    font.pixelSize: Style.font.caption + 2
    font.bold: chip.selected || chip.tinted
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
