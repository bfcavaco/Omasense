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
  id: diskCard
  property var panel: null
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }
  visible: panel.cardOn("storage")
  pal: panel.pal
  order: 5
  ready: panel.ready
  icon: "\u{F02CA}"
  title: strings.t("storage")
  accent: panel.pal.orange
  property real readShown: panel.s ? panel.s.io.read : 0
  property real writeShown: panel.s ? panel.s.io.write : 0
  Behavior on readShown { Glide { span: panel.glideMs } }
  Behavior on writeShown { Glide { span: panel.glideMs } }

  // Legend for the chart's two lines, with their current rates.
  Row {
    width: parent.width
    spacing: 18
    Repeater {
      model: [
        { key: "read", color: panel.pal.cyan },
        { key: "write", color: panel.pal.orange }
      ]
      Row {
        required property var modelData
        spacing: 6
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: 8; height: 8; radius: 4
          color: modelData.color
        }
        PlainText {
          text: strings.t(modelData.key)
          color: panel.pal.muted
          font.pixelSize: Style.font.caption + 2
        }
        PlainText {
          text: panel.s ? Fmt.ioRate(modelData.key === "read" ? diskCard.readShown : diskCard.writeShown) : "—"
          color: modelData.color
          font.pixelSize: Style.font.caption + 2
          font.bold: true
        }
      }
    }
  }

  AreaChart {

    glideMs: panel.glideMs
    width: parent.width
    height: 60 + panel.chartBonus
    series: [
      { values: panel.h.read || [], color: panel.pal.cyan },
      { values: panel.h.write || [], color: panel.pal.orange }
    ]
    floorMax: 1048576
    // Disk rates run from a few KB/s to GB/s: on a linear scale a read
    // burst flattens every write to the floor.
    logFloor: 4096
    fillTop: 0.22
    capacity: panel.omasense ? panel.omasense.capacity - 1 : 60
    revision: panel.omasense ? panel.omasense.revision : 0
    slideMs: panel.slideMs
    gridColor: panel.pal.faint
    labelColor: panel.pal.muted
    maxLabel: function(v) { return Fmt.ioRate(v) }
  }

  Repeater {
    model: panel.s ? panel.s.disks : []

    Column {
      required property var modelData
      readonly property real frac: modelData.total ? modelData.used / modelData.total : 0
      width: parent.width
      spacing: 4

      Item {
        width: parent.width
        height: mountText.implicitHeight
        PlainText {
          id: mountText
          width: parent.width * 0.55
          text: modelData.mount + "  " + modelData.fs
          color: panel.pal.text
          font.pixelSize: Style.font.caption + 2
        }
        PlainText {
          anchors.right: parent.right
          text: Fmt.bytes(modelData.used) + " / " + Fmt.bytes(modelData.total) + "  " + Fmt.pct(parent.parent.frac * 100)
          color: panel.pal.muted
          font.pixelSize: Style.font.caption + 2
        }
      }
      MeterBar {
        glideMs: panel.glideMs
        width: parent.width
        value: parent.frac
        color: Fmt.loadColor(parent.frac * 100, panel.pal.orange, panel.pal.warn, panel.pal.bad)
        trackColor: panel.pal.faint
      }
    }
  }
}
