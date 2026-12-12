import QtQuick
import qs.Commons
import "Fmt.js" as Fmt

// One upright bar per core, coloured by how busy it is.
Item {
  id: root

  property var values: []
  property var freqs: []
  property color okColor: "green"
  property color warnColor: "yellow"
  property color badColor: "red"
  property color trackColor: Qt.rgba(1, 1, 1, 0.06)
  property color labelColor: "gray"
  // The load figure above each bar, outside it, so the bar's colour never
  // reaches it.
  property color valueColor: "white"
  readonly property int valueSpace: Math.ceil(valueProbe.height) + 2
  PlainText { id: valueFont; visible: false; text: "0"; font.pixelSize: Math.max(8, Style.font.caption - 1); font.bold: true }
  PlainText { id: signFont; visible: false; text: "%"; font.pixelSize: Math.max(6, Style.font.caption - 3); font.bold: true }
  TextMetrics { id: valueProbe; font: valueFont.font; text: "0" }
  TextMetrics { id: signProbe; font: signFont.font; text: "%" }

  // The bars keep their 28 px; the figures take the strip above.
  implicitHeight: 40 + valueSpace
  property int glideMs: 1000

  Row {
    id: row
    anchors.fill: parent
    anchors.topMargin: root.valueSpace
    anchors.bottomMargin: 12
    spacing: 4
    readonly property real barWidth: (width - spacing * Math.max(0, root.values.length - 1)) / Math.max(1, root.values.length)

    Repeater {
      model: root.values.length

      Item {
        id: core
        required property int index
        readonly property real load: root.values[index] || 0
        // The figure above the bar glides with it.
        property real loadShown: load
        Behavior on loadShown { Glide { span: root.glideMs } }
        width: row.barWidth
        height: row.height

        Rectangle {
          anchors.fill: parent
          radius: 3
          color: root.trackColor
        }
        Rectangle {
          id: fill
          anchors.bottom: parent.bottom
          width: parent.width
          radius: 3
          height: Math.max(3, Math.min(parent.height, parent.height * core.load / 100))
          color: Fmt.loadColor(core.load, root.okColor, root.warnColor, root.badColor)
          Behavior on height { Glide { span: root.glideMs } }
          Behavior on color { ColorAnimation { duration: Style.duration(root.glideMs) } }
        }
        // The load in small figures above the bar, the percent sign a size
        // smaller beside it so "100%" fits a narrow bar. Without the sign
        // where only "100" fits; left out below that.
        Row {
          id: valueRow
          readonly property bool withSign: valueProbe.advanceWidth * 3 + signProbe.advanceWidth + 2 <= core.width
          anchors.bottom: parent.top
          anchors.bottomMargin: 2
          anchors.horizontalCenter: parent.horizontalCenter
          visible: valueProbe.advanceWidth * 3 + 2 <= core.width
          PlainText {
            id: valueText
            text: String(Math.round(core.loadShown))
            color: root.valueColor
            font: valueFont.font
            elide: Text.ElideNone
          }
          PlainText {
            id: signText
            visible: valueRow.withSign
            anchors.baseline: valueText.baseline
            text: "%"
            color: root.valueColor
            font: signFont.font
            elide: Text.ElideNone
          }
        }
        PlainText {
          anchors.top: parent.bottom
          anchors.topMargin: 1
          anchors.horizontalCenter: parent.horizontalCenter
          text: String(core.index)
          color: root.labelColor
          font.pixelSize: Math.max(8, Style.font.caption + 2 - 2)
          opacity: 0.7
        }
      }
    }
  }
}
