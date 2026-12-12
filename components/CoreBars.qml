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
  // The load figure inside the top of each bar: light over the track,
  // dark once the bar's colour reaches up under it.
  property color valueColor: "white"
  property color valueOnFillColor: "black"

  implicitHeight: 40
  property int glideMs: 1000

  Row {
    id: row
    anchors.fill: parent
    anchors.bottomMargin: 12
    spacing: 4
    readonly property real barWidth: (width - spacing * Math.max(0, root.values.length - 1)) / Math.max(1, root.values.length)

    Repeater {
      model: root.values.length

      Item {
        id: core
        required property int index
        readonly property real load: root.values[index] || 0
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
        // The load, in small figures, inside the top of the bar, the
        // percent sign a size smaller beside it so "100%" fits a narrow
        // bar. Without the sign where only "100" fits; left out below that.
        Row {
          id: valueRow
          readonly property bool withSign: valueProbe.advanceWidth * 3 + signProbe.advanceWidth + 2 <= core.width
          // Over the coloured fill or over the empty track.
          readonly property color ink: fill.height >= core.height - (y + height / 2) ? root.valueOnFillColor : root.valueColor
          anchors.top: parent.top
          anchors.topMargin: 2
          anchors.horizontalCenter: parent.horizontalCenter
          visible: valueProbe.advanceWidth * 3 + 2 <= core.width && core.height >= height + 6
          PlainText {
            id: valueText
            text: String(Math.round(core.load))
            color: valueRow.ink
            font.pixelSize: Math.max(8, Style.font.caption - 1)
            font.bold: true
            elide: Text.ElideNone
          }
          PlainText {
            id: signText
            visible: valueRow.withSign
            anchors.baseline: valueText.baseline
            text: "%"
            color: valueRow.ink
            font.pixelSize: Math.max(6, Style.font.caption - 3)
            font.bold: true
            elide: Text.ElideNone
          }
        }
        TextMetrics { id: valueProbe; font: valueText.font; text: "0" }
        TextMetrics { id: signProbe; font: signText.font; text: "%" }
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
