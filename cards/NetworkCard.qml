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
  id: netCard
  property var panel: null
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }
  visible: panel.cardOn("network")
  pal: panel.pal
  order: 4
  ready: panel.ready
  icon: "\u{F0317}"
  title: strings.t("network")
  accent: panel.pal.cyan
  readonly property var n: panel.s ? panel.s.net : null
  readonly property var primary: {
    if (!n) return null
    for (var i = 0; i < n.ifaces.length; i++) if (n.ifaces[i].name === n.primary) return n.ifaces[i]
    return null
  }
  property real rxShown: n ? n.rx : 0
  property real txShown: n ? n.tx : 0
  Behavior on rxShown { Glide { span: panel.glideMs } }
  Behavior on txShown { Glide { span: panel.glideMs } }
  headline: primary ? primary.name + (primary.speed ? " · " + Fmt.rate(primary.speed * 125000) : "") : strings.t("offline")

  Row {
    width: parent.width
    readonly property real cell: width / 2

    Column {
      width: parent.cell
      spacing: 0
      PlainText {
        text: "\u{F0045} " + strings.t("download")
        color: panel.pal.muted
        font.pixelSize: Style.font.caption + 2
      }
      PlainText {
        text: netCard.n ? Fmt.rate(netCard.rxShown) : "—"
        color: panel.pal.green
        font.pixelSize: Style.font.subtitle + 6
        font.bold: true
      }
    }
    Column {
      width: parent.cell
      spacing: 0
      PlainText {
        text: "\u{F005D} " + strings.t("upload")
        color: panel.pal.muted
        font.pixelSize: Style.font.caption + 2
      }
      PlainText {
        text: netCard.n ? Fmt.rate(netCard.txShown) : "—"
        color: panel.pal.blue
        font.pixelSize: Style.font.subtitle + 6
        font.bold: true
      }
    }
  }

  AreaChart {

    glideMs: panel.glideMs
    width: parent.width
    height: 76 + panel.chartBonus
    series: [
      { values: panel.h.rx || [], color: panel.pal.green },
      { values: panel.h.tx || [], color: panel.pal.blue }
    ]
    floorMax: 1250
    // Round numbers of bits, no headroom and close steps: a 1 Gb/s line
    // running flat out fills the chart to 1 Gb/s, not 1.6 or 2.
    scaleUnit: 8
    headroom: 1
    fineScale: true
    fillTop: 0.22
    capacity: panel.omasense ? panel.omasense.capacity - 1 : 60
    revision: panel.omasense ? panel.omasense.revision : 0
    slideMs: panel.slideMs
    gridColor: panel.pal.faint
    labelColor: panel.pal.muted
    maxLabel: function(v) { return Fmt.rate(v) }
  }

  Row {
    width: parent.width
    readonly property real cell: width / 3
    Stat {
      width: parent.cell
      label: strings.t("address")
      value: netCard.primary && netCard.primary.ip ? netCard.primary.ip : "—"
      labelColor: panel.pal.muted; valueColor: panel.pal.text
    }
    Stat {
      width: parent.cell
      label: strings.t("gateway")
      value: netCard.n && netCard.n.gateway ? netCard.n.gateway : "—"
      labelColor: panel.pal.muted; valueColor: panel.pal.text
    }
    Stat {
      width: parent.cell
      label: netCard.n && netCard.n.ping.host ? strings.t("latency").arg(netCard.n.ping.host) : strings.t("latencyOff")
      value: !netCard.n || !netCard.n.ping.host ? "—"
           : netCard.n.ping.ok === false ? strings.t("noInternet")
           : netCard.n.ping.ms !== null ? netCard.n.ping.ms.toFixed(1) + " ms" : "…"
      labelColor: panel.pal.muted
      valueColor: netCard.n && netCard.n.ping.ok === false ? panel.pal.bad : panel.pal.text
    }
  }

  Column {
    width: parent.width
    spacing: 4

    Repeater {
      model: netCard.n ? netCard.n.ifaces : []

      Item {
        required property var modelData
        width: parent.width
        height: ifName.implicitHeight

        Rectangle {
          id: dot
          width: 6; height: 6; radius: 3
          anchors.verticalCenter: parent.verticalCenter
          color: modelData.up ? panel.pal.green : panel.pal.muted
        }
        PlainText {
          id: ifName
          anchors.left: dot.right
          anchors.leftMargin: 6
          width: 132
          text: (modelData.wireless ? "\u{F05A9} " : "\u{F0200} ") + modelData.name
          color: panel.pal.text
          font.pixelSize: Style.font.caption + 2
        }
        PlainText {
          anchors.left: ifName.right
          anchors.right: ifRates.left
          anchors.rightMargin: 6
          // The main interface's address is already shown above.
          text: modelData.name === netCard.n.primary ? "" : (modelData.ip || "")
          color: panel.pal.muted
          font.pixelSize: Style.font.caption + 2
        }
        PlainText {
          id: ifRates
          anchors.right: parent.right
          text: modelData.up ? "↓ " + Fmt.rate(modelData.rx) + "  ↑ " + Fmt.rate(modelData.tx) : "—"
          color: panel.pal.muted
          font.pixelSize: Style.font.caption + 2
          elide: Text.ElideNone
        }
      }
    }
  }
}
