import QtQuick

// A small icon drawn for a chip: "close" (a cross) or "chevron" (pointing
// down). Painted by QPainter into a canvas the size of the chip, every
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

  renderStrategy: Canvas.Immediate
  onColorChanged: requestPaint()
  onKindChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    var cx = width / 2, cy = height / 2 + lift
    var a = Math.round(Math.min(width, height) * size * 2) / 2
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
