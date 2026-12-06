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
  id: svcCard
  property var panel: null
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }
  visible: panel.cardOn("services")
  readonly property var sv: panel.s ? panel.s.services : null
  pal: panel.pal
  order: 8
  ready: panel.ready
  icon: "\u{F048B}"
  title: strings.t("services")
  accent: sv && sv.failed > 0 ? panel.pal.bad : panel.pal.green
  headline: sv ? strings.t("running").arg(sv.running) : ""
  readonly property int rowHeight: Math.round((Style.font.caption + 2) * 1.6) + 4
  // The desktop panel's spare pixels (svcPad), a whole pixel to each of the
  // first rows, so the card still reaches the bottom of the screen.
  function rowPad(i) {
    var pad = svcCard.scrolls ? 0 : (panel.svcPad || 0)
    var n = panel.svcRows
    if (pad <= 0 || n <= 0) return 0
    return Math.floor(pad / n) + (i < pad % n ? 1 : 0)
  }

  Row {
    width: parent.width
    readonly property real cell: width / 3
    Stat {
      width: parent.cell
      label: strings.t("system")
      value: svcCard.sv ? String(svcCard.sv.system) : "—"
      labelColor: panel.pal.muted; valueColor: panel.pal.text
    }
    Stat {
      width: parent.cell
      label: strings.t("user")
      value: svcCard.sv ? String(svcCard.sv.user) : "—"
      labelColor: panel.pal.muted; valueColor: panel.pal.text
    }
    Stat {
      width: parent.cell
      label: strings.t("failed")
      value: svcCard.sv ? String(svcCard.sv.failed) : "—"
      labelColor: panel.pal.muted
      valueColor: svcCard.sv && svcCard.sv.failed > 0 ? panel.pal.bad : panel.pal.green
    }
  }

  Repeater {
    model: svcCard.sv ? svcCard.sv.failedList : []
    PlainText {
      required property var modelData
      width: parent.width
      text: "\u{F0028}  " + modelData.name + (modelData.user ? "  (" + strings.t("user") + ")" : "")
      color: panel.pal.bad
      font.pixelSize: Style.font.caption + 2
    }
  }

  // The window gives the list a set height (svcListHeight) and scrolls it
  // under the fixed counts; on the desktop it takes the rows it has.
  readonly property bool scrolls: !!panel.svcListHeight && panel.svcListHeight > 0
  readonly property real listBoxHeight: listBox.height
  Item {
    id: listBox
    width: parent.width
    height: svcCard.scrolls ? panel.svcListHeight : svcColumn.implicitHeight
    clip: svcCard.scrolls

    Flickable {
      id: svcFlick
      anchors.fill: parent
      contentWidth: width
      contentHeight: svcColumn.implicitHeight
      interactive: svcCard.scrolls
      boundsBehavior: Flickable.StopAtBounds

  Column {
    id: svcColumn
    width: parent.width
    spacing: 0

    Repeater {
      model: svcCard.sv ? svcCard.sv.list.slice(0, panel.svcRows) : []

      Item {
        required property var modelData
        required property int index
        width: parent.width
        height: svcCard.rowHeight + svcCard.rowPad(index)

        Rectangle {
          id: svcDot
          width: 6; height: 6; radius: 3
          anchors.verticalCenter: parent.verticalCenter
          color: modelData.user ? panel.pal.accent : panel.pal.green
        }
        PlainText {
          id: svcName
          anchors.left: svcDot.right
          anchors.leftMargin: 8
          anchors.verticalCenter: parent.verticalCenter
          width: Math.min(implicitWidth, parent.width * 0.55)
          text: modelData.name
          color: panel.pal.text
          font.pixelSize: Style.font.caption + 2
        }
        PlainText {
          anchors.left: svcName.right
          anchors.leftMargin: 10
          anchors.right: parent.right
          anchors.rightMargin: svcCard.scrolls ? 8 : 0
          anchors.verticalCenter: parent.verticalCenter
          horizontalAlignment: Text.AlignRight
          // Some units' description only repeats their name.
          text: modelData.desc.indexOf(modelData.name) === 0 || modelData.desc.indexOf("[") === 0 ? "" : modelData.desc
          color: panel.pal.muted
          font.pixelSize: Style.font.caption + 2
        }
      }
    }
  }
    }

    // A thin scroll indicator, as in the process table.
    Rectangle {
      visible: svcCard.scrolls && svcFlick.contentHeight > svcFlick.height
      anchors.right: parent.right
      width: 3
      radius: 1.5
      color: Qt.rgba(1, 1, 1, 0.18)
      y: svcFlick.visibleArea.yPosition * svcFlick.height
      height: Math.max(20, svcFlick.visibleArea.heightRatio * svcFlick.height)
    }
  }

  PlainText {
    width: parent.width
    visible: !!(svcCard.sv && svcCard.sv.running > panel.svcRows)
    text: svcCard.sv ? strings.t("more").arg(svcCard.sv.running - panel.svcRows) : ""
    color: panel.pal.muted
    font.pixelSize: Style.font.caption + 2
  }
}
