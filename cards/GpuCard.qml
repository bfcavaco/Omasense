import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../components"
import "../components/Fmt.js" as Fmt

// One dashboard card, shared by the desktop panel and the window. `panel`
// is whichever of the two hosts it: it provides the sample (s), history (h),
// palette (pal), motion (glideMs, slideMs, dur) and layout (chartBonus,
// procRows, svcRows, cardOn).

Card {
  id: gpuCard
  property var panel: null
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }
  visible: panel.cardOn("gpu") && !!(panel.s && panel.s.gpu)
  pal: panel.pal
  order: 2
  ready: panel.ready
  icon: "\u{F08AE}"
  title: strings.t("gpu")
  accent: panel.pal.magenta
  headline: panel.s && panel.s.gpu
    ? panel.s.gpu.name + (panel.s.gpu.cores ? " · " + strings.t("cores").arg(panel.s.gpu.cores) : "")
    : ""

  readonly property var g: panel.s && panel.s.gpu ? panel.s.gpu : null

  Row {
    width: parent.width
    spacing: 12

    Ring {

      glideMs: panel.glideMs
      id: gpuRing
      width: panel.ringSize || 88; height: width
      anchors.verticalCenter: parent.verticalCenter
      value: gpuCard.g && gpuCard.g.util !== null ? gpuCard.g.util : 0
      okColor: panel.pal.magenta
      warnColor: panel.pal.warn
      badColor: panel.pal.bad
      textColor: panel.pal.bright
      captionColor: panel.pal.muted
      trackColor: panel.pal.faint
      caption: gpuCard.g ? Fmt.mhz(gpuCard.g.freqMhz) : ""
    }
    AreaChart {
      glideMs: panel.glideMs
      width: parent.width - gpuRing.width - 12
      height: (panel.ringSize || 88) + panel.chartBonus
      series: [{ values: panel.h.gpu || [], color: panel.pal.magenta }]
      fixedMax: 100
      capacity: panel.omasense ? panel.omasense.capacity - 1 : 60
      revision: panel.omasense ? panel.omasense.revision : 0
      slideMs: panel.slideMs
      gridColor: panel.pal.faint
    }
  }

  Row {
    id: gpuStats
    width: parent.width
    readonly property real cell: width / 3
    readonly property var g: panel.s && panel.s.gpu ? panel.s.gpu : null
    property real powerShown: g ? g.powerW : 0
    Behavior on powerShown { Glide { span: panel.glideMs } }
    Stat {
      width: parent.cell
      label: strings.t("power")
      value: gpuStats.g ? gpuStats.powerShown.toFixed(1) + " W" : "—"
      labelColor: panel.pal.muted; valueColor: panel.pal.text
    }
    Stat {
      width: parent.cell
      label: strings.t("temperature")
      value: gpuStats.g ? Fmt.temp(gpuStats.g.temp) : "—"
      labelColor: panel.pal.muted
      valueColor: gpuStats.g && gpuStats.g.temp > 80 ? panel.pal.bad : panel.pal.text
    }
    Stat {
      width: parent.cell
      label: strings.t("gpuMemory")
      // Unified memory on Apple silicon: share of the machine's RAM.
      readonly property real ramTotal: panel.s && panel.s.mem ? panel.s.mem.total : 0
      value: gpuStats.g && gpuStats.g.memTotal
        ? Fmt.bytes(gpuStats.g.memUsed)
          + (ramTotal > 0 ? " · " + Math.round(gpuStats.g.memUsed / ramTotal * 100) + "%" : "")
        : "—"
      labelColor: panel.pal.muted; valueColor: panel.pal.text
    }
  }
}
