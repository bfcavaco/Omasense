import QtQuick
import QtQuick.Shapes
import qs.Commons
import "Fmt.js" as Fmt

// Scrolling area chart. Each new sample lands just past the right edge and
// the whole plot glides one step left at constant speed for the length of one
// refresh interval, so the strip moves continuously whatever the cadence.
// Changes of scale ease in like a spring.
Item {
  id: chart

  // [{ values: [...], color: "#hex" }]; the last value is the newest.
  property var series: []
  property int capacity: 60
  property real fixedMax: 0
  property real floorMax: 1
  property real headroom: 1.1
  property real scaleUnit: 1
  property bool fineScale: false
  // Above 0, a logarithmic scale from this value up to the max: for rates
  // that span kilobytes to gigabytes, so a small one beside a big burst
  // still shows. 0 keeps the scale linear.
  property real logFloor: 0
  property int revision: 0
  property int slideMs: 600
  property int glideMs: 1000
  property color gridColor: Qt.rgba(1, 1, 1, 0.06)
  property var maxLabel: null   // function(max) -> string, or null for none
  property color labelColor: "gray"
  property real fillTop: 0.32

  // Charts with a scale label keep a strip at the top for it, so the line
  // never runs over the text.
  readonly property real plotTop: maxLabel !== null ? scaleLabel.implicitHeight + 4 : 2
  readonly property real step: width / Math.max(1, capacity - 1)
  readonly property real targetMax: {
    if (fixedMax > 0) return fixedMax
    var m = 0
    for (var s = 0; s < series.length; s++) {
      var v = series[s].values || []
      for (var i = 0; i < v.length; i++) if (v[i] > m) m = v[i]
    }
    // The scale steps through round numbers of the unit the label shows
    // (bits for network rates), with headroom over the peak.
    return Fmt.niceMax(m * scaleUnit * headroom, floorMax * scaleUnit, fineScale) / scaleUnit
  }
  property real shownMax: targetMax
  Behavior on shownMax { Glide { span: chart.glideMs } }

  clip: true

  function frac(v) {
    if (logFloor > 0) {
      if (!(v > logFloor)) return 0
      return Math.log(v / logFloor) / Math.log(Math.max(logFloor * 1.0001, shownMax) / logFloor)
    }
    return v / Math.max(1e-9, shownMax)
  }

  function linePoints(values) {
    var pts = []
    var n = values.length
    if (n === 0 || width <= 0 || height <= 0) return pts
    var top = plotTop
    var h = height - top - 1
    for (var i = 0; i < n; i++) {
      var x = width + step - (n - 1 - i) * step
      var y = top + h - Math.max(0, Math.min(1, frac(values[i]))) * h
      pts.push(Qt.point(x, y))
    }
    return Fmt.smooth(pts, 4)
  }

  function fillPoints(line) {
    if (line.length === 0) return []
    var pts = [Qt.point(line[0].x, height)]
    for (var i = 0; i < line.length; i++) pts.push(line[i])
    pts.push(Qt.point(line[line.length - 1].x, height))
    return pts
  }

  // The slide restarts with every sample. A slideMs of 0 (animations off, or
  // the desktop panel paused while nobody sees it) leaves the strip at the
  // end of its step, so it moves one step per sample; when it comes back,
  // the strip picks up where it would have been had it never stopped.
  property double sampledAt: 0
  function slideFrom(elapsed) {
    slide.stop()
    var full = slideMs > 0 ? Style.duration(Math.max(120, slideMs)) : 0
    var left = full - elapsed
    if (full <= 0 || left < 16) { track.x = -step; return }
    track.x = -step * elapsed / full
    slide.duration = left
    slide.start()
  }
  onRevisionChanged: { sampledAt = Date.now(); slideFrom(0) }
  onSlideMsChanged: slideFrom(Math.max(0, Date.now() - sampledAt))

  // Quiet grid: three hairlines.
  Repeater {
    model: 3
    Rectangle {
      required property int index
      width: chart.width
      height: 1
      y: Math.round(chart.plotTop + (chart.height - chart.plotTop) * index / 3)
      color: chart.gridColor
    }
  }

  Item {
    id: track
    width: chart.width + chart.step
    height: chart.height
    x: -chart.step

    NumberAnimation on x {
      id: slide
      running: false
      to: -chart.step
      // Constant speed over the whole interval: the strip never stops
      // while it can be seen.
      easing.type: Easing.Linear
    }

    Repeater {
      model: chart.series

      Shape {
        id: shape
        required property var modelData
        readonly property var line: chart.linePoints(modelData.values || [])
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        asynchronous: false

        ShapePath {
          strokeWidth: -1
          strokeColor: "transparent"
          fillGradient: LinearGradient {
            x1: 0; y1: 0; x2: 0; y2: chart.height
            GradientStop { position: 0; color: Qt.alpha(shape.modelData.color, chart.fillTop) }
            GradientStop { position: 1; color: Qt.alpha(shape.modelData.color, 0.0) }
          }
          PathPolyline { path: chart.fillPoints(shape.line) }
        }

        ShapePath {
          strokeWidth: 1.6
          strokeColor: shape.modelData.color
          fillColor: "transparent"
          joinStyle: ShapePath.RoundJoin
          capStyle: ShapePath.RoundCap
          PathPolyline { path: shape.line }
        }
      }
    }
  }

  PlainText {
    id: scaleLabel
    visible: chart.maxLabel !== null
    text: chart.maxLabel ? chart.maxLabel(chart.targetMax) : ""
    color: chart.labelColor
    font.pixelSize: Style.font.caption + 2
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.rightMargin: 2
    opacity: 0.8
  }
}
