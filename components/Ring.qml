import QtQuick
import QtQuick.Shapes
import qs.Commons
import "Fmt.js" as Fmt

// Circular gauge, 0–100. The arc and the number both ease to each new value.
Item {
  id: ring

  property real value: 0
  // The arc's colour follows the value as it is drawn, mid-glide included:
  // the ok colour, easing to warn around 60% and to bad around 85%.
  property color okColor: "white"
  property color warnColor: okColor
  property color badColor: warnColor
  readonly property color color: Fmt.loadBlend(level, okColor, warnColor, badColor)
  property color trackColor: Qt.rgba(1, 1, 1, 0.08)
  // 7 px at the desktop size, and in step when the gauge is drawn larger.
  property real thickness: Math.max(4, Math.round(width * 0.08))
  property string caption: ""
  property color textColor: "white"
  property color captionColor: "gray"

  property int glideMs: 1000

  property real shown: Math.max(0, Math.min(100, value))
  Behavior on shown { Glide { span: ring.glideMs } }
  // A glide that turns round can run a hair past its target; the gauge
  // never reads past 0–100.
  readonly property real level: Math.max(0, Math.min(100, shown))

  implicitWidth: 92
  implicitHeight: 92

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeWidth: ring.thickness
      strokeColor: ring.trackColor
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      PathAngleArc {
        centerX: ring.width / 2; centerY: ring.height / 2
        radiusX: (ring.width - ring.thickness) / 2; radiusY: (ring.height - ring.thickness) / 2
        startAngle: 135; sweepAngle: 270
      }
    }

    ShapePath {
      strokeWidth: ring.thickness
      strokeColor: ring.color
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      PathAngleArc {
        centerX: ring.width / 2; centerY: ring.height / 2
        radiusX: (ring.width - ring.thickness) / 2; radiusY: (ring.height - ring.thickness) / 2
        startAngle: 135; sweepAngle: Math.max(0.5, 270 * ring.level / 100)
      }
    }
  }

  Column {
    anchors.centerIn: parent
    anchors.verticalCenterOffset: 2
    spacing: -2

    PlainText {
      anchors.horizontalCenter: parent.horizontalCenter
      text: Math.round(ring.level) + "%"
      color: ring.textColor
      font.pixelSize: Math.round(ring.width * 0.22)
      font.bold: true
    }
    PlainText {
      anchors.horizontalCenter: parent.horizontalCenter
      text: ring.caption
      color: ring.captionColor
      font.pixelSize: Math.max(Style.font.caption, Math.round(ring.width * 0.12))
      visible: text.length > 0
    }
  }
}
