import QtQuick
import qs.Commons

// A small label over a value.
Column {
  id: stat
  property string label: ""
  property string value: ""
  property color labelColor: "gray"
  property color valueColor: "white"
  spacing: 1

  PlainText {
    width: stat.width
    text: stat.label
    color: stat.labelColor
    font.pixelSize: Style.font.caption + 2
  }
  PlainText {
    width: stat.width
    text: stat.value
    color: stat.valueColor
    font.pixelSize: Style.font.bodySmall + 2
    font.bold: true
    rightPadding: 6
  }
}
