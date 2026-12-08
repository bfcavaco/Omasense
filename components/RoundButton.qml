import QtQuick
import qs.Commons

// A small round icon button, translucent in its tint like the rest of
// Omasense: the colour shows through the card, stronger on hover, and the
// icon takes it in full. An even size, so an even-sized icon sits exactly
// in the middle; the icon is placed by its measured ink.
Rectangle {
  id: rb
  property string glyph: ""
  property color tint: "white"
  property int fontPx: 12
  property int nudgeX: 0
  signal clicked()

  opacity: enabled ? 1 : 0.35
  radius: width / 2
  color: Qt.alpha(tint, rbMouse.containsMouse && enabled ? 0.42 : 0.22)
  border.width: 1
  border.color: Qt.alpha(tint, 0.35)

  TextMetrics { id: rbInk; font: rbLabel.font; text: rb.glyph }
  PlainText {
    id: rbLabel
    x: Math.round(rb.width / 2 - (rbInk.tightBoundingRect.x + rbInk.tightBoundingRect.width / 2)) + rb.nudgeX
    y: Math.round(rb.height / 2 - (baselineOffset + rbInk.tightBoundingRect.y + rbInk.tightBoundingRect.height / 2))
    renderType: Text.QtRendering
    text: rb.glyph
    color: rb.tint
    font.pixelSize: rb.fontPx
    font.bold: true
    elide: Text.ElideNone
  }
  MouseArea {
    id: rbMouse
    anchors.fill: parent
    hoverEnabled: true
    enabled: rb.enabled
    cursorShape: Qt.PointingHandCursor
    onClicked: rb.clicked()
  }
}
