import QtQuick
import qs.Commons
import qs.Commons as Commons

// One settings line: a label on the left, its control on the right.
Item {
  id: row
  property string label: ""
  default property alias control: slot.data

  width: parent ? parent.width : 0
  implicitHeight: Math.max(labelText.implicitHeight, slot.childrenRect.height)

  PlainText {
    id: labelText
    anchors.left: parent.left
    anchors.right: slot.left
    anchors.rightMargin: 10
    anchors.verticalCenter: parent.verticalCenter
    text: row.label
    color: Commons.Color.foreground
    font.pixelSize: Style.font.caption + 2
  }
  Item {
    id: slot
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    width: childrenRect.width
    height: childrenRect.height
  }
}
