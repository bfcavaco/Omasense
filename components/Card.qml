import QtQuick
import qs.Commons

// One section of the dashboard: a translucent pane with a header line.
Rectangle {
  id: card

  property string icon: ""
  property string title: ""
  property string headline: ""
  // Optional coloured glyph and value shown before the muted headline.
  property string headlineIcon: ""
  property color headlineIconColor: "white"
  property string headlineValue: ""
  property color headlineValueColor: "white"
  property color accent: "white"
  property var pal: ({})
  property int order: 0
  property bool ready: false
  default property alias content: body.data

  readonly property int pad: 14
  function dur(ms) { return pal.motion === false ? 0 : Style.duration(ms) }

  width: 380
  implicitHeight: column.implicitHeight + pad * 2
  height: implicitHeight
  radius: pal.radius !== undefined ? pal.radius : 16
  color: pal.card || Qt.rgba(0, 0, 0, 0.6)
  border.width: 1
  border.color: pal.cardBorder || Qt.rgba(1, 1, 1, 0.08)

  // Staggered entrance the first time data arrives.
  opacity: ready ? 1 : 0
  transform: Translate { id: lift; y: card.ready ? 0 : 8 }
  Behavior on opacity {
    SequentialAnimation {
      PauseAnimation { duration: dur(card.order * 45) }
      NumberAnimation { duration: dur(220); easing.type: Easing.OutCubic }
    }
  }
  // Height changes glide; a card whose height is already being animated
  // frame by frame (the panel's settings unfolding) turns this off, as a
  // glide restarted on every frame only trails behind and stutters.
  property bool glideHeight: true
  Behavior on height { enabled: card.glideHeight; NumberAnimation { duration: dur(220); easing.type: Easing.OutCubic } }

  Column {
    id: column
    x: card.pad
    y: card.pad
    width: card.width - card.pad * 2
    spacing: 8

    Item {
      width: parent.width
      height: titleText.implicitHeight
      visible: card.title.length > 0

      PlainText {
        id: iconText
        text: card.icon
        color: card.accent
        font.pixelSize: Style.font.subtitle + 4
        anchors.verticalCenter: parent.verticalCenter
        elide: Text.ElideNone
      }
      PlainText {
        id: titleText
        anchors.left: iconText.right
        anchors.leftMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: card.title
        color: card.pal.text || "white"
        font.pixelSize: Style.font.subtitle + 2
        font.bold: true
        font.letterSpacing: 0.4
      }
      PlainText {
        id: headlineText
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, Math.min(implicitWidth,
          parent.width - titleText.x - titleText.width - 16 - headlineExtras.width))
        horizontalAlignment: Text.AlignRight
        text: card.headline
        color: card.pal.muted || "gray"
        font.pixelSize: Style.font.bodySmall + 2
      }
      Row {
        id: headlineExtras
        anchors.right: headlineText.left
        anchors.rightMargin: card.headline.length && width > 0 ? 6 : 0
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6
        PlainText {
          anchors.verticalCenter: parent.verticalCenter
          visible: card.headlineIcon.length > 0
          text: card.headlineIcon
          color: card.headlineIconColor
          font.pixelSize: Style.font.bodySmall + 4
          elide: Text.ElideNone
        }
        PlainText {
          anchors.verticalCenter: parent.verticalCenter
          visible: card.headlineValue.length > 0
          text: card.headlineValue
          color: card.headlineValueColor
          font.pixelSize: Style.font.bodySmall + 2
          font.bold: true
          elide: Text.ElideNone
        }
      }
    }

    Column {
      id: body
      width: parent.width
      spacing: 8
    }
  }
}
