import QtQuick
import qs.Commons

// A pill button, used for the refresh cadence and the layout toggles.
Rectangle {
  id: chip
  property string text: ""
  property bool selected: false
  // A colour to tint the chip with: a
  // translucent wash of it, stronger on hover, and the label in full.
  property color tint: "transparent"
  // Selected chips take the accent the same way.
  readonly property color wash: tint.a > 0 ? tint : selected ? (pal.accent || "white") : "transparent"
  readonly property bool tinted: wash.a > 0
  property var pal: ({})
  signal clicked()
  function dur(ms) { return pal.motion === false ? 0 : Style.duration(ms) }

  // An icon-only chip is a circle; one with words, a pill.
  // Whole pixels: a text line can be a fraction of a pixel tall, and a
  // chip that size puts every chip after it in a row off the pixel grid, so
  // what is drawn inside it can no longer sit exactly in its middle.
  // Words centred on their ink rather than their line box (which keeps
  // room for descenders, so capitals sat high): for a chip of capitals.
  property bool inkCentred: false
  property int pixelSize: Style.font.caption + 2
  readonly property bool byInk: iconOnly || inkCentred
  implicitWidth: iconOnly ? implicitHeight
    : inkCentred ? Math.ceil(ink.tightBoundingRect.width) + 26
    : Math.ceil(label.implicitWidth) + 16
  implicitHeight: Math.ceil(label.implicitHeight) + 8
  radius: height / 2
  color: tinted ? Qt.alpha(wash, mouse.containsMouse ? 0.42 : 0.24)
       : mouse.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.04)
  border.width: 1
  border.color: tinted ? Qt.alpha(wash, 0.4) : Qt.rgba(1, 1, 1, 0.08)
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
    anchors.horizontalCenter: chip.byInk ? undefined : parent.horizontalCenter
    anchors.verticalCenter: chip.byInk ? undefined : parent.verticalCenter
    x: chip.byInk ? Math.round(chip.width / 2 - (ink.tightBoundingRect.x + ink.tightBoundingRect.width / 2)) : 0
    y: chip.byInk ? Math.round(chip.height / 2 - (baselineOffset + ink.tightBoundingRect.y + ink.tightBoundingRect.height / 2)) : 0
    text: chip.text
    color: chip.tinted ? chip.wash : (chip.pal.text || "white")
    font.pixelSize: chip.pixelSize
    font.bold: chip.tinted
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
