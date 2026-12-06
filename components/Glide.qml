import QtQuick
import qs.Commons

// The motion every live value uses. It glides for a whole refresh interval
// and, when the next sample retargets it mid-way, keeps the speed it already
// has instead of stopping and starting again, so readings drift continuously
// rather than stepping once per sample.
SmoothedAnimation {
  property int span: 1000
  velocity: -1
  // span 0 (animations off) jumps straight to the new value.
  duration: span > 0 ? Style.duration(span) : 0
  // Short ease at the ends, mostly steady motion in between.
  maximumEasingTime: Style.duration(Math.round(span * 0.35))
  // A reading that turns back (load rising, then falling) slows down and
  // turns round; Sync would jump straight to the new value instead.
  reversingMode: SmoothedAnimation.Eased
}
