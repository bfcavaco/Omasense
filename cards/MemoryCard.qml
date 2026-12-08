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
  id: memCard
  property var panel: null
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }
  visible: panel.cardOn("memory")
  pal: panel.pal
  order: 3
  ready: panel.ready
  icon: "\u{F035B}"
  title: strings.t("memory")
  accent: panel.pal.green
  headline: panel.s ? strings.t("ofTotal").arg(Fmt.bytes(panel.s.mem.total)) : ""

  readonly property var m: panel.s ? panel.s.mem : null
  property real usedShown: m ? m.used : 0
  Behavior on usedShown { Glide { span: panel.glideMs } }

  Row {
    width: parent.width
    spacing: 12

    Ring {

      glideMs: panel.glideMs
      id: memRing
      width: panel.ringSize || 88; height: width
      anchors.verticalCenter: parent.verticalCenter
      value: memCard.m && memCard.m.total ? memCard.m.used / memCard.m.total * 100 : 0
      okColor: panel.pal.green
      warnColor: panel.pal.warn
      badColor: panel.pal.bad
      textColor: panel.pal.bright
      captionColor: panel.pal.muted
      trackColor: panel.pal.faint
      caption: memCard.m ? Fmt.bytes(memCard.usedShown) : ""
    }
    AreaChart {
      glideMs: panel.glideMs
      width: parent.width - memRing.width - 12
      height: (panel.ringSize || 88) + panel.chartBonus
      // RAM in green and, when there is swap, its use in the swap bar's
      // yellow, both as a share of their own size.
      series: memCard.m && memCard.m.swapTotal > 0
        ? [{ values: panel.h.mem || [], color: panel.pal.green }, { values: panel.h.swap || [], color: panel.pal.yellow }]
        : [{ values: panel.h.mem || [], color: panel.pal.green }]
      fixedMax: 100
      capacity: panel.omasense ? panel.omasense.capacity - 1 : 60
      revision: panel.omasense ? panel.omasense.revision : 0
      slideMs: panel.slideMs
      gridColor: panel.pal.faint
    }
  }

  Column {
    width: parent.width
    spacing: 5

    Item {
      width: parent.width
      height: ramLabel.implicitHeight
      PlainText {
        id: ramLabel
        text: strings.t("ram")
        color: panel.pal.text
        font.pixelSize: Style.font.caption + 2
      }
      PlainText {
        anchors.right: parent.right
        text: memCard.m ? strings.t("usedCache").arg(Fmt.bytes(memCard.m.used)).arg(Fmt.bytes(memCard.m.cached)) : ""
        color: panel.pal.muted
        font.pixelSize: Style.font.caption + 2
      }
    }
    MeterBar {
      glideMs: panel.glideMs
      width: parent.width
      value: memCard.m && memCard.m.total ? memCard.m.used / memCard.m.total : 0
      secondary: memCard.m && memCard.m.total ? Math.min(memCard.m.cached, memCard.m.total - memCard.m.used) / memCard.m.total : 0
      color: panel.pal.green
      trackColor: panel.pal.faint
    }
  }

  Column {
    width: parent.width
    spacing: 5
    visible: !!(memCard.m && memCard.m.swapTotal > 0)

    Item {
      width: parent.width
      height: swapLabel.implicitHeight
      PlainText {
        id: swapLabel
        text: strings.t("swap")
        color: panel.pal.text
        font.pixelSize: Style.font.caption + 2
      }
      PlainText {
        anchors.right: parent.right
        text: memCard.m ? Fmt.bytes(memCard.m.swapUsed) + " / " + Fmt.bytes(memCard.m.swapTotal) : ""
        color: panel.pal.muted
        font.pixelSize: Style.font.caption + 2
      }
    }
    MeterBar {
      glideMs: panel.glideMs
      width: parent.width
      value: memCard.m && memCard.m.swapTotal ? memCard.m.swapUsed / memCard.m.swapTotal : 0
      color: panel.pal.yellow
      trackColor: panel.pal.faint
    }
  }
}
