import QtQuick
import qs.Commons

// A small label over a value.
Column {
  id: stat
  property string label: ""
  property string value: ""
  property string detail: ""
  property color labelColor: "gray"
  property color valueColor: "white"
  spacing: 1

  PlainText {
    width: stat.width
    text: stat.label
    color: stat.labelColor
    font.pixelSize: Style.font.caption + 2
  }
  // The value, then an optional muted detail after it on the same baseline.
  Item {
    width: stat.width
    height: valueText.implicitHeight
    PlainText {
      id: valueText
      width: Math.min(implicitWidth, stat.width - (detailText.visible ? detailText.implicitWidth + 5 : 0))
      text: stat.value
      color: stat.valueColor
      font.pixelSize: Style.font.bodySmall + 2
      font.bold: true
      rightPadding: detailText.visible ? 0 : 6
    }
    PlainText {
      id: detailText
      visible: stat.detail.length > 0
      anchors.left: valueText.right
      anchors.leftMargin: 5
      anchors.right: parent.right
      y: valueText.baselineOffset - baselineOffset
      text: stat.detail
      color: stat.labelColor
      font.pixelSize: Style.font.caption + 2
      rightPadding: 6
    }
  }
}
