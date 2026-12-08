import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../components"
import "../components/Fmt.js" as Fmt

// One CPU core in the window's CPU tab: its load as a gauge with its clock,
// and its own load history. Performance and efficiency cores take the
// CPU blue and cyan.
Card {
  id: core
  property var panel: null
  property int coreIndex: 0
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }

  readonly property var c: panel && panel.s ? panel.s.cpu : null
  readonly property string kind: c && c.coreKinds && c.coreKinds.length > coreIndex ? c.coreKinds[coreIndex] : ""
  readonly property color tint: kind === "E" ? panel.pal.cyan : panel.pal.blue
  readonly property real load: c && c.cores && c.cores.length > coreIndex ? c.cores[coreIndex] : 0
  readonly property real mhz: c && c.freqs && c.freqs.length > coreIndex ? c.freqs[coreIndex] : 0

  pal: panel.pal
  ready: panel.ready
  order: 2 + coreIndex

  Row {
    width: parent.width
    spacing: 12

    Ring {
      id: ring
      width: panel.coreRing || 84; height: width
      anchors.verticalCenter: parent.verticalCenter
      glideMs: panel.glideMs
      thickness: Math.max(6, Math.round(width * 0.07))
      value: core.load
      okColor: core.tint
      warnColor: panel.pal.warn
      badColor: panel.pal.bad
      textColor: panel.pal.bright
      captionColor: panel.pal.muted
      trackColor: panel.pal.faint
      caption: core.mhz ? Fmt.mhz(core.mhz) : ""
    }

    Column {
      width: parent.width - ring.width - 12
      spacing: 4

      Item {
        width: parent.width
        height: coreName.implicitHeight
        PlainText {
          id: coreName
          text: strings.t("core").arg(core.coreIndex)
          color: panel.pal.text
          font.pixelSize: Style.font.bodySmall + 2
          font.bold: true
          elide: Text.ElideNone
        }
        PlainText {
          anchors.left: coreName.right
          anchors.leftMargin: 8
          anchors.baseline: coreName.baseline
          visible: core.kind !== ""
          text: strings.t(core.kind === "E" ? "core.E" : "core.P")
          color: core.tint
          font.pixelSize: Style.font.caption + 2
          elide: Text.ElideNone
        }
      }
      AreaChart {
        width: parent.width
        height: panel.coreChart || 50
        glideMs: panel.glideMs
        series: [{ values: panel.h.cores && panel.h.cores[core.coreIndex] ? panel.h.cores[core.coreIndex] : [], color: core.tint }]
        fixedMax: 100
        capacity: panel.omasense ? panel.omasense.capacity - 1 : 60
        revision: panel.omasense ? panel.omasense.revision : 0
        slideMs: panel.slideMs
        gridColor: panel.pal.faint
      }
    }
  }
}
