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
        // The load, in small figures, inside the top of the bar; left out
        // when the bar is too narrow for "100".
        PlainText {
          id: valueText
          anchors.top: parent.top
          anchors.topMargin: 2
          anchors.horizontalCenter: parent.horizontalCenter
          visible: valueProbe.advanceWidth * 3 + 2 <= core.width && core.height >= implicitHeight + 6
          text: String(Math.round(core.load))
          // Over the coloured fill or over the empty track.
          color: fill.height >= core.height - (y + height / 2) ? root.valueOnFillColor : root.valueColor
          font.pixelSize: Math.max(8, Style.font.caption - 1)
          font.bold: true
          elide: Text.ElideNone
        }
        TextMetrics { id: valueProbe; font: valueText.font; text: "0" }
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
