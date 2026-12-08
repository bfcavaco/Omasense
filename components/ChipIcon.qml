import QtQuick

// A small icon drawn for a chip: "close" (a cross), "chevron" (pointing
// down), "window" (a window with its title bar) or "side" (a screen with one
// side filled, the right one unless fillLeft). Painted by QPainter into a canvas the size of the chip, every
// stroke mirrored about the canvas's exact middle, so the ink is the same
// pixel for pixel on both sides. Font glyphs (hinted, snapped) and rotated
// rectangles (edge antialiasing that leans to one side) both left icons a
// fraction of a pixel off centre, which shows at this size.
Canvas {
  id: icon
  property string kind: "close"
  property color color: "white"
  // Half the span of the strokes, as a share of the canvas.
  property real size: 0.17
  property real stroke: 2.5
  // Moves the ink down by this many pixels (a chevron's ink gathers at its
  // point, so centred to the letter it reads as sitting high).
  property real lift: 0
  property bool fillLeft: false

  renderStrategy: Canvas.Immediate
  onColorChanged: requestPaint()
  onKindChanged: requestPaint()
  onFillLeftChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    var cx = width / 2, cy = height / 2 + lift
    var a = Math.round(Math.min(width, height) * size * 2) / 2
    if (kind === "window" || kind === "side") {
      // A 12 x 10 frame on whole pixels around the middle: even sizes in
      // an even chip leave the same gap on every side.
      var w = 12, h = 10, x = cx - w / 2, y = Math.round(cy - h / 2), line = 1.5
      ctx.fillStyle = icon.color
      ctx.fillRule = Qt.OddEvenFill
      ctx.beginPath()
      ctx.roundedRect(x, y, w, h, 2, 2)
      var top = kind === "window" ? 3 : line
      var inner = kind === "side" ? 4 : 0
      var ix = x + line + (kind === "side" && fillLeft ? inner : 0)
      ctx.rect(ix, y + top, w - 2 * line - inner, h - top - line)
      ctx.fill()
      return
    }
    ctx.strokeStyle = icon.color
    ctx.lineWidth = stroke
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    ctx.beginPath()
    if (kind === "chevron") {
      var b = a / 2
      ctx.moveTo(cx - a, cy - b)
      ctx.lineTo(cx, cy + b)
      ctx.lineTo(cx + a, cy - b)
    } else {
      ctx.moveTo(cx - a, cy - a)
      ctx.lineTo(cx + a, cy + a)
      ctx.moveTo(cx + a, cy - a)
      ctx.lineTo(cx - a, cy + a)
    }
    ctx.stroke()
  }
}
