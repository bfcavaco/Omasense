import QtQuick
import qs.Commons

// Every label in Omasense goes through here: plain text only, since process,
// service and interface names come from the system and must never be read
// as rich text.
Text {
  textFormat: Text.PlainText
  font.family: Style.fontFamily
  font.pixelSize: Style.font.body + 2
  elide: Text.ElideRight
  maximumLineCount: 1
  renderType: Text.NativeRendering
}
