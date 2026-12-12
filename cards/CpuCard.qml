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
  id: cpuCard
  property var panel: null
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }
  visible: panel.cardOn("cpu")
  pal: panel.pal
  order: 1
  ready: panel.ready
  icon: "\u{F0EE0}"
  title: strings.t("cpu")
  accent: panel.pal.blue
  headline: panel.s ? panel.s.cpuModel + " · " + strings.t("cores").arg(panel.s.cores) : ""

  Row {
    width: parent.width
    spacing: 12

    Ring {

      glideMs: panel.glideMs
      id: cpuRing
      width: panel.ringSize || 88; height: width
      anchors.verticalCenter: parent.verticalCenter
      value: panel.s ? panel.s.cpu.total : 0
      color: panel.pal.blue
      textColor: panel.pal.bright
      captionColor: panel.pal.muted
      trackColor: panel.pal.faint
      caption: panel.s ? Fmt.mhz(panel.s.cpu.freqMhz) : ""
    }
    AreaChart {
      glideMs: panel.glideMs
      width: parent.width - cpuRing.width - 12
      height: (panel.ringSize || 88) + panel.chartBonus
      series: [{ values: panel.h.cpu || [], color: panel.pal.blue }]
      fixedMax: 100
      capacity: panel.omasense ? panel.omasense.capacity - 1 : 60
      revision: panel.omasense ? panel.omasense.revision : 0
      slideMs: panel.slideMs
      gridColor: panel.pal.faint
    }
  }

  CoreBars {

    glideMs: panel.glideMs
    width: parent.width
    // Taller in the window, where there is room.
    height: panel.coreBarsHeight || implicitHeight
    values: panel.s ? panel.s.cpu.cores : []
    okColor: panel.pal.blue
    warnColor: panel.pal.warn
    badColor: panel.pal.bad
    trackColor: panel.pal.faint
    labelColor: panel.pal.muted
    valueColor: panel.pal.text
    valueOnFillColor: panel.pal.background || "#1a1b26"
  }

  // Performance and efficiency cores apart (the ring averages them),
  // and where the CPU time goes: the kernel, or waiting for storage.
  // Uniform CPUs show programs, kernel and I/O wait instead.
  Row {
    id: cpuStats
    width: parent.width
    readonly property real cell: width / 3
    readonly property var c: panel.s ? panel.s.cpu : null
    readonly property var p: c && c.clusters && c.clusters.length > 1 ? c.clusters[0] : null
    readonly property var e: c && c.clusters && c.clusters.length > 1 ? c.clusters[1] : null
    readonly property var split: c && c.split ? c.split : ({ user: 0, system: 0, iowait: 0 })
    property real pUtil: p ? p.util : 0
    property real eUtil: e ? e.util : 0
    property real pGhz: p ? p.freqMhz / 1000 : 0
    property real eGhz: e ? e.freqMhz / 1000 : 0
    property real user: split.user
    property real sys: split.system
    property real io: split.iowait
    Behavior on pUtil { Glide { span: panel.glideMs } }
    Behavior on eUtil { Glide { span: panel.glideMs } }
    Behavior on pGhz { Glide { span: panel.glideMs } }
    Behavior on eGhz { Glide { span: panel.glideMs } }
    Behavior on user { Glide { span: panel.glideMs } }
    Behavior on sys { Glide { span: panel.glideMs } }
    Behavior on io { Glide { span: panel.glideMs } }

    function pct(v) { v = Math.max(0, Math.min(100, v)); return (v < 10 ? v.toFixed(1) : Math.round(v)) + "%" }

    Stat {
      width: parent.cell
      label: cpuStats.p ? strings.t("pCores").arg(cpuStats.p.count) : strings.t("cpuUser")
      value: !cpuStats.c ? "—"
        : cpuStats.pct(cpuStats.p ? cpuStats.pUtil : cpuStats.user)
      detail: cpuStats.p ? cpuStats.pGhz.toFixed(1) + " GHz" : ""
      labelColor: panel.pal.muted; valueColor: panel.pal.text
    }
    Stat {
      width: parent.cell
      label: cpuStats.e ? strings.t("eCores").arg(cpuStats.e.count) : strings.t("cpuKernel")
      value: !cpuStats.c ? "—"
        : cpuStats.pct(cpuStats.e ? cpuStats.eUtil : cpuStats.sys)
      detail: cpuStats.e ? cpuStats.eGhz.toFixed(1) + " GHz" : ""
      labelColor: panel.pal.muted; valueColor: panel.pal.text
    }
    Stat {
      width: parent.cell
      label: cpuStats.p ? strings.t("kernelIo") : strings.t("ioWait")
      value: !cpuStats.c ? "—"
        : cpuStats.pct(cpuStats.p ? cpuStats.sys : cpuStats.io)
      detail: cpuStats.p && cpuStats.c ? "I/O " + cpuStats.pct(cpuStats.io) : ""
      labelColor: panel.pal.muted
      valueColor: !cpuStats.p && cpuStats.io >= 10 ? panel.pal.warn : panel.pal.text
    }
  }
}
