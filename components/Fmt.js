.pragma library

function bytes(v, decimals) {
  v = Number(v) || 0
  var units = ["B", "KB", "MB", "GB", "TB", "PB"]
  var i = 0
  while (Math.abs(v) >= 1024 && i < units.length - 1) { v /= 1024; i++ }
  var d = decimals === undefined ? (v >= 100 || i === 0 ? 0 : 1) : decimals
  return v.toFixed(d) + " " + units[i]
}

// Network speeds read better in bits per second, the unit links are sold in.
function rate(bytesPerSec) {
  var v = (Number(bytesPerSec) || 0) * 8
  var units = ["b/s", "Kb/s", "Mb/s", "Gb/s", "Tb/s"]
  var i = 0
  while (v >= 1000 && i < units.length - 1) { v /= 1000; i++ }
  return v.toFixed(v >= 100 || i === 0 ? 0 : 1) + " " + units[i]
}

function ioRate(bytesPerSec) {
  return bytes(bytesPerSec) + "/s"
}

function pct(v) {
  return Math.round(Number(v) || 0) + "%"
}

function mhz(v) {
  v = Number(v) || 0
  return v >= 1000 ? (v / 1000).toFixed(2) + " GHz" : Math.round(v) + " MHz"
}

function uptime(seconds) {
  var s = Math.floor(Number(seconds) || 0)
  var d = Math.floor(s / 86400)
  var h = Math.floor((s % 86400) / 3600)
  var m = Math.floor((s % 3600) / 60)
  if (d > 0) return d + "d " + h + "h " + m + "m"
  if (h > 0) return h + "h " + m + "m"
  return m + "m"
}

function temp(c) {
  if (c === null || c === undefined) return "—"
  return Math.round(c) + "°C"
}

// Catmull-Rom through the samples, as a polyline of points the Shape can draw.
// Gives the area charts their soft curves without a custom renderer.
function smooth(points, steps) {
  if (points.length < 3) return points
  var out = [points[0]]
  for (var i = 0; i < points.length - 1; i++) {
    var p0 = points[Math.max(0, i - 1)]
    var p1 = points[i]
    var p2 = points[i + 1]
    var p3 = points[Math.min(points.length - 1, i + 2)]
    for (var s = 1; s <= steps; s++) {
      var t = s / steps
      var t2 = t * t
      var t3 = t2 * t
      var x = 0.5 * ((2 * p1.x) + (-p0.x + p2.x) * t + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2 + (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3)
      var y = 0.5 * ((2 * p1.y) + (-p0.y + p2.y) * t + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2 + (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3)
      // No overshoot: the curve stays between the two samples it joins, so
      // a run at 100% never bulges past the top of the chart.
      y = Math.max(Math.min(p1.y, p2.y), Math.min(Math.max(p1.y, p2.y), y))
      out.push(Qt.point(x, y))
    }
  }
  return out
}

// A scale that steps through round numbers, so the y axis does not jitter.
// With fine, the steps are closer (1, 1.25, 1.5, 2, 2.5, 3, 4, 5, 6, 8),
// so a value just over a round number does not double the scale.
function niceMax(v, floor, fine) {
  v = Math.max(Number(v) || 0, floor || 1)
  var exp = Math.pow(10, Math.floor(Math.log(v) / Math.LN10))
  var f = v / exp
  var steps = fine ? [1, 1.25, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10] : [1, 2, 2.5, 5, 10]
  var n = 10
  for (var i = 0; i < steps.length; i++) if (f <= steps[i] * 1.0000001) { n = steps[i]; break }
  return n * exp
}

// Load colour ramp: theme green -> yellow -> red.
function loadColor(p, ok, warn, bad) {
  p = Number(p) || 0
  if (p >= 85) return bad
  if (p >= 60) return warn
  return ok
}

// loadColor without the steps: the colour blends across a band 10 points
// wide around each threshold, so a gauge easing from one value to another
// changes colour little by little as it goes, not at once.
function loadBlend(p, ok, warn, bad) {
  p = Number(p) || 0
  if (p >= 80) return mix(warn, bad, Math.min(1, (p - 80) / 10))
  if (p >= 55) return mix(ok, warn, Math.min(1, (p - 55) / 10))
  return ok
}

function mix(a, b, t) {
  if (t <= 0) return a
  if (t >= 1) return b
  return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t,
                 a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t)
}

// Whether the rectangles [x, y, w, h] together cover the box (x, y, w, h)
// whole: the desktop panel stops moving when windows hide all of it. The
// box is cut into vertical strips at every rectangle edge, and each strip
// must be filled top to bottom by the rectangles that span it.
function covers(rects, x, y, w, h) {
  if (!(w > 0) || !(h > 0)) return true
  var xs = [x, x + w]
  var i
  for (i = 0; i < rects.length; i++) {
    var r = rects[i]
    if (r[0] > x && r[0] < x + w) xs.push(r[0])
    if (r[0] + r[2] > x && r[0] + r[2] < x + w) xs.push(r[0] + r[2])
  }
  xs.sort(function(a, b) { return a - b })
  for (var s = 0; s + 1 < xs.length; s++) {
    var a = xs[s], b = xs[s + 1]
    if (b - a <= 0) continue
    var spans = []
    for (i = 0; i < rects.length; i++) {
      var q = rects[i]
      if (q[0] <= a && q[0] + q[2] >= b) spans.push([q[1], q[1] + q[3]])
    }
    spans.sort(function(p, n) { return p[0] - n[0] })
    var reach = y
    for (i = 0; i < spans.length && reach < y + h; i++) {
      if (spans[i][0] > reach) return false
      if (spans[i][1] > reach) reach = spans[i][1]
    }
    if (reach < y + h) return false
  }
  return true
}
