import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import "components"
import "components/Fmt.js" as Fmt

// The dashboard on one monitor: a layer-shell surface on the Bottom layer,
// above the wallpaper and below every window, pinned to a top corner. It
// respects the bar's exclusive zone, so it starts just under the bar.
PanelWindow {
  id: panel

  property var omasense: null
  property string screenName: ""
  readonly property var s: omasense ? omasense.sample : null
  readonly property var h: omasense ? omasense.history : ({})
  readonly property var pal: omasense ? omasense.pal : ({})
  readonly property bool ready: s !== null
  readonly property int cardWidth: 380
  readonly property int gap: 10
  readonly property int edge: 16

  visible: !remapping && (omasense ? omasense.shown && omasense.showOn(screenName) : false)
  color: "transparent"
  exclusionMode: ExclusionMode.Normal
  WlrLayershell.layer: WlrLayer.Bottom
  // Hyprland blurs what is behind "bfcavaco-omasense" only (looknfeel.lua).
  // A layer surface keeps the namespace it was made with, so a change of
  // blur unmaps the panel for a moment and maps a new surface.
  readonly property string layerName: omasense && !omasense.blur ? "bfcavaco-omasense-clear" : "bfcavaco-omasense"
  WlrLayershell.namespace: layerName
  property bool remapping: false
  onLayerNameChanged: {
    remapping = true
    remapTimer.restart()
  }
  Timer {
    id: remapTimer
    interval: 50
    onTriggered: panel.remapping = false
  }
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  // Always anchored to the left edge; the side is a distance from it, so a
  // switch of side can slide the panel across the screen.
  anchors {
    top: true
    left: true
  }
  readonly property bool onRight: omasense ? omasense.side === "right" : true
  readonly property int sideX: onRight
    ? Math.max(edge, (screen ? screen.width : 2560) - implicitWidth - edge)
    : edge
  property int slideX: sideX
  margins {
    top: edge
    left: slideX
  }
  // Glides when the side changes; settles at once when it is only the
  // screen or the panel's own width that changed.
  property bool shownOnRight: onRight
  onSideXChanged: {
    if (onRight !== shownOnRight || slideAnim.running) {
      if (shownOnRight !== onRight) crossFade.restart()
      shownOnRight = onRight
      slideAnim.stop()
      slideAnim.from = slideX
      slideAnim.to = sideX
      slideAnim.start()
    } else {
      slideX = sideX
    }
  }
  // The translucent columns would show through each other where they
  // cross, so the secondary one steps out of the way while they pass.
  SequentialAnimation {
    id: crossFade
    NumberAnimation { target: colB; property: "opacity"; to: 0; duration: panel.dur(140); easing.type: Easing.OutCubic }
    PauseAnimation { duration: panel.dur(220) }
    NumberAnimation { target: colB; property: "opacity"; to: 1; duration: panel.dur(180); easing.type: Easing.OutCubic }
  }

  NumberAnimation {
    id: slideAnim
    target: panel
    property: "slideX"
    duration: panel.dur(520)
    easing.type: Easing.InOutCubic
  }

  implicitWidth: panel.cardWidth * 2 + panel.gap
  implicitHeight: Math.max(60, colA.implicitHeight, colB.implicitHeight)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // One sample's worth of scroll takes exactly one interval (plus a hair,
  // so a sample arriving a little late never leaves the strip standing).
  // Live values glide for a little longer than one interval, so they are
  // always moving towards the latest sample and never sit still waiting.
  readonly property bool animate: omasense ? omasense.animate : true
  property bool settingsOpen: false
  function cardOn(key) { return omasense ? omasense.cardShown(key) : true }
  // Every card but the overview, which holds these settings.
  readonly property var cardKeys: ["cpu", "gpu", "memory", "network", "storage", "sensors", "processes", "services"]
  readonly property int glideMs: !animate ? 0 : omasense ? omasense.interval * 1000 + 150 : 5150
  readonly property int slideMs: !animate ? 0 : omasense ? omasense.interval * 1000 + 40 : 5040
  // Every duration in the panel, so the animations setting stops them all.
  function dur(ms) { return animate ? Style.duration(ms) : 0 }

  // ------------------------------------------------------------ fill layout
  //
  // Both columns stretch to the height the screen leaves free (less what a
  // bar or other panel reserves). The main column hands the spare height to
  // its line charts; the other one to more process and service rows.

  readonly property var hyprMonitor: screen ? Hyprland.monitorFor(screen) : null
  readonly property var reserved: {
    var o = hyprMonitor ? hyprMonitor.lastIpcObject : null
    return o && o.reserved && o.reserved.length === 4 ? o.reserved : [0, 0, 0, 0]
  }
  readonly property int availableHeight: Math.max(400,
    (screen ? screen.height : 1440) - reserved[1] - reserved[3] - edge * 2)

  readonly property bool fill: !(omasense && omasense.compact)
  property int chartBonus: 0
  property int procRows: 6
  property int svcRows: 8

  function stackHeight(column) {
    var total = 0
    var shown = 0
    for (var i = 0; i < column.children.length; i++) {
      var c = column.children[i]
      if (!c.visible) continue
      total += c.implicitHeight
      shown++
    }
    return total + Math.max(0, shown - 1) * gap
  }

  function relayout() {
    if (!ready) return
    if (!fill) {
      chartBonus = 0; procRows = 4; svcRows = 0
      return
    }
    // Main column: the spare height goes to the line charts, evenly.
    var charts = [cpuCard, gpuCard, memCard, netCard, diskCard].filter(function(c) { return c.visible }).length
    var spareA = availableHeight - stackHeight(colA)
    var bonus = charts ? Math.max(0, Math.floor(chartBonus + spareA / charts)) : 0
    if (Math.abs(bonus - chartBonus) >= 1) chartBonus = bonus

    // Other column: rows for processes first, the rest for services; all
    // of it to whichever of the two is shown alone.
    var procOn = procCard.visible, svcOn = svcCard.visible
    var prh = procCard.rowHeight, srh = svcCard.rowHeight
    var spareB = availableHeight - stackHeight(colB)
    var free = spareB + (procOn ? procRows * prh : 0) + (svcOn ? svcRows * srh : 0)
    var svcMax = svcCard.sv ? svcCard.sv.list.length : 0
    var procs = procRows, svcs = svcRows
    if (procOn && svcOn) {
      procs = Math.max(4, Math.min(20, Math.floor(free * 0.42 / prh)))
      svcs = Math.max(0, Math.min(svcMax, Math.floor((free - procs * prh) / srh)))
    } else if (procOn) {
      procs = Math.max(4, Math.min(48, Math.floor(free / prh)))
    } else if (svcOn) {
      svcs = Math.max(0, Math.min(svcMax, Math.floor(free / srh)))
    }
    if (procs !== procRows) procRows = procs
    if (svcs !== svcRows) svcRows = svcs
  }

  Timer {
    id: relayoutTimer
    interval: 80
    onTriggered: panel.relayout()
  }
  function scheduleRelayout() { relayoutTimer.restart() }
  onAvailableHeightChanged: scheduleRelayout()
  // Recheck on every sample too: a change that leaves a column's height as
  // it is (the services list coming back after an empty answer) would
  // otherwise never prompt a new layout, and the panel would stay short.
  Connections {
    target: panel.omasense
    function onRevisionChanged() { panel.scheduleRelayout() }
  }
  onReadyChanged: scheduleRelayout()
  onFillChanged: scheduleRelayout()

  // The main column sits against the screen edge; the two columns trade
  // places, gliding past each other, while the panel crosses the screen.
  Item {
    id: columns
    width: panel.implicitWidth
    height: panel.implicitHeight

    Column {
      id: colA
      z: 1
      x: panel.onRight ? panel.cardWidth + panel.gap : 0
      Behavior on x { NumberAnimation { duration: panel.dur(520); easing.type: Easing.InOutCubic } }
      width: panel.cardWidth
      spacing: panel.gap
      onImplicitHeightChanged: panel.scheduleRelayout()

    // ------------------------------------------------------------ overview
    Card {
      id: overview
      pal: panel.pal
      order: 0
      ready: panel.ready

      Item {
        width: parent.width
        height: hostCol.implicitHeight + hostCol.y

        Column {
          id: hostCol
          // Raised so the top of the name (or logo) lines up with the top of
          // the uptime digits, on the card's inner edge.
          y: -(hostName.baselineOffset + hostInk.tightBoundingRect.y)
          width: parent.width
          spacing: 2

          // Only the host name shares its line with the uptime; the lines
          // under it use the card's full width.
          PlainText {
            id: hostName
            width: parent.width - uptimeLabel.implicitWidth - uptimeValue.implicitWidth - 18
            text: panel.s ? panel.s.host : "Omasense"
            // Hidden under the logo, but still sets the line's size and the
            // baseline the uptime sits on.
            color: overviewLogo.visible ? "transparent" : panel.pal.bright
            font.pixelSize: Style.font.display
            font.bold: true
          }
          PlainText {
            width: parent.width
            text: panel.s ? (panel.s.board || panel.s.cpuModel) : ""
            color: panel.pal.text
            font.pixelSize: Style.font.bodySmall + 2
          }
          PlainText {
            width: parent.width
            text: panel.s ? panel.s.os + " · " + panel.s.kernel : ""
            color: panel.pal.muted
            font.pixelSize: Style.font.caption + 2
          }
        }

        // On an Omarchy host named "omarchy", the Omarchy wordmark in a
        // gradient of the theme's colours, drawn over the name's own ink.
        TextMetrics {
          id: hostInk
          font: hostName.font
          text: hostName.text
        }
        Item {
          id: overviewLogo
          readonly property string svg: (Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy") + "/logo.svg"
          visible: !!(panel.s && String(panel.s.host).toLowerCase() === "omarchy") && logoImg.status === Image.Ready
          x: hostName.x + hostInk.tightBoundingRect.x
          y: hostCol.y + hostName.y + hostName.baselineOffset + hostInk.tightBoundingRect.y
          height: hostInk.tightBoundingRect.height
          width: height * 1215 / 285

          Image {
            id: logoImg
            anchors.fill: parent
            source: "file://" + overviewLogo.svg
            sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
            fillMode: Image.PreserveAspectFit
            smooth: true
            visible: false
            layer.enabled: true
          }
          Rectangle {
            id: logoGradient
            anchors.fill: parent
            visible: false
            layer.enabled: true
            gradient: Gradient {
              orientation: Gradient.Horizontal
              GradientStop { position: 0.0; color: panel.pal.accent }
              GradientStop { position: 0.5; color: panel.pal.magenta }
              GradientStop { position: 1.0; color: panel.pal.cyan }
            }
          }
          MultiEffect {
            anchors.fill: parent
            source: logoGradient
            maskEnabled: true
            maskSource: logoImg
            // Follow the mask's own antialiased alpha.
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
          }
        }

        // Uptime in the top right corner, label before value on one baseline.
        PlainText {
          id: uptimeValue
          anchors.right: parent.right
          // Top of the digits on the card's inner edge, so the gap above
          // matches the gap to its right.
          y: -(baselineOffset + uptimeInk.tightBoundingRect.y)
          text: panel.s ? Fmt.uptime(panel.s.uptime) : "—"
          color: panel.pal.accent
          font.pixelSize: Style.font.subtitle + 2
          font.bold: true
          elide: Text.ElideNone
        }
        TextMetrics {
          id: uptimeInk
          font: uptimeValue.font
          text: "0123456789"
        }
        PlainText {
          id: uptimeLabel
          anchors.right: uptimeValue.left
          anchors.rightMargin: 6
          anchors.baseline: uptimeValue.baseline
          text: strings.t("uptime")
          color: panel.pal.muted
          font.pixelSize: Style.font.caption + 2
          elide: Text.ElideNone
        }
      }

      // Refresh cadence and layout.
      Item {
        width: parent.width
        height: cadence.implicitHeight

        Row {
          id: cadence
          spacing: 5
          anchors.verticalCenter: parent.verticalCenter

          PlainText {
            anchors.verticalCenter: parent.verticalCenter
            text: "\u{F0450}"
            color: panel.pal.muted
            font.pixelSize: Style.font.body + 2
            elide: Text.ElideNone
            rightPadding: 2
          }
          Repeater {
            model: panel.omasense ? panel.omasense.intervals : []
            Chip {
              required property var modelData
              pal: panel.pal
              text: modelData < 1 ? Math.round(modelData * 1000) + "ms" : modelData + "s"
              selected: panel.omasense.interval === modelData
              onClicked: panel.omasense.updateSetting("interval", modelData)
            }
          }
        }

        Row {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: 5
          // Shown only while there is a newer version on GitHub.
          Chip {
            readonly property string st: panel.omasense ? panel.omasense.updateState : "idle"
            visible: st === "available" || st === "updating" || st === "failed"
            pal: panel.pal
            selected: st === "available"
            // Icon only: the cadence chips leave no room for a word. Accent
            // fill while an update waits, a warning sign if one failed.
            text: st === "failed" ? "\u{F0026}" : st === "updating" ? "\u{F0450}" : "\u{F06B0}"
            onClicked: if (st !== "updating") panel.omasense.applyUpdate()
          }
          Chip {
            pal: panel.pal
            text: panel.omasense && panel.omasense.side === "right" ? "\u{F10AA}" : "\u{F10AB}"
            onClicked: panel.omasense.updateSetting("side", panel.omasense.side === "right" ? "left" : "right")
          }
          Chip {
            pal: panel.pal
            text: "\u{F0493}"
            selected: panel.settingsOpen
            onClicked: panel.settingsOpen = !panel.settingsOpen
          }
        }
      }

      // Settings, folded under the cadence row.
      Item {
        id: settingsPane
        width: parent.width
        height: panel.settingsOpen ? settingsCol.implicitHeight + 4 : 0
        visible: height > 0
        clip: true
        opacity: panel.settingsOpen ? 1 : 0
        Behavior on height { NumberAnimation { duration: panel.dur(220); easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: panel.dur(panel.settingsOpen ? 180 : 120); easing.type: Easing.OutCubic } }

        Column {
          id: settingsCol
          y: 4
          width: parent.width
          spacing: 8

          Rectangle { width: parent.width; height: 1; color: panel.pal.faint }

          SettingRow {
            label: strings.t("set.animations")
            Toggle {
              pal: panel.pal
              checked: panel.omasense ? panel.omasense.animate : true
              onToggled: value => panel.omasense.updateSetting("animations", value)
            }
          }
          SettingRow {
            label: strings.t("set.transparency")
            Row {
              spacing: 8
              Slider {
                id: transSlider
                anchors.verticalCenter: parent.verticalCenter
                width: 140
                pal: panel.pal
                from: 0; to: 0.8; stepSize: 0.01
                value: panel.omasense ? 1 - panel.omasense.cardOpacity : 0.22
                onMoved: v => panel.omasense.updateSetting("opacity", Math.round((1 - v) * 100) / 100, false)
                onCommitted: v => panel.omasense.updateSetting("opacity", Math.round((1 - v) * 100) / 100)
              }
              PlainText {
                anchors.verticalCenter: parent.verticalCenter
                width: 36
                horizontalAlignment: Text.AlignRight
                text: Math.round(transSlider.value * 100) + "%"
                color: panel.pal.muted
                font.pixelSize: Style.font.caption + 2
                elide: Text.ElideNone
              }
            }
          }
          SettingRow {
            label: strings.t("set.blur")
            Toggle {
              pal: panel.pal
              checked: panel.omasense ? panel.omasense.blur : true
              onToggled: value => panel.omasense.updateSetting("blur", value)
            }
          }
          SettingRow {
            label: strings.t("set.autostart")
            Toggle {
              pal: panel.pal
              checked: panel.omasense ? panel.omasense.autostart : true
              onToggled: value => panel.omasense.updateSetting("autostart", value)
            }
          }
          SettingRow {
            label: strings.t("set.updates")
            Toggle {
              pal: panel.pal
              checked: panel.omasense ? panel.omasense.checkUpdates : true
              onToggled: value => panel.omasense.updateSetting("updates", value)
            }
          }
          SettingRow {
            label: strings.t("set.refresh")
            Row {
              spacing: 4
              Repeater {
                model: panel.omasense ? panel.omasense.intervals : []
                Chip {
                  required property var modelData
                  pal: panel.pal
                  text: modelData < 1 ? Math.round(modelData * 1000) + "ms" : modelData + "s"
                  selected: panel.omasense.interval === modelData
                  onClicked: panel.omasense.updateSetting("interval", modelData)
                }
              }
            }
          }
          Column {
            width: parent.width
            spacing: 6
            PlainText {
              width: parent.width
              text: strings.t("set.cards")
              color: panel.pal.text
              font.pixelSize: Style.font.caption + 2
            }
            Flow {
              width: parent.width
              spacing: 4
              Repeater {
                model: panel.cardKeys
                Chip {
                  required property string modelData
                  pal: panel.pal
                  text: strings.t(modelData)
                  selected: panel.cardOn(modelData)
                  onClicked: panel.omasense.toggleCard(modelData)
                }
              }
            }
          }
          SettingRow {
            label: strings.t("set.position")
            Row {
              spacing: 4
              Repeater {
                model: ["left", "right"]
                Chip {
                  required property string modelData
                  pal: panel.pal
                  text: strings.t("set." + modelData)
                  selected: panel.omasense && panel.omasense.side === modelData
                  onClicked: panel.omasense.updateSetting("side", modelData)
                }
              }
            }
          }
        }
      }
    }

    // ------------------------------------------------------------------ cpu
    Card {
      id: cpuCard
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
          width: 88; height: 88
          anchors.verticalCenter: parent.verticalCenter
          value: panel.s ? panel.s.cpu.total : 0
          color: Fmt.loadColor(value, panel.pal.blue, panel.pal.warn, panel.pal.bad)
          textColor: panel.pal.bright
          captionColor: panel.pal.muted
          trackColor: panel.pal.faint
          caption: panel.s ? Fmt.mhz(panel.s.cpu.freqMhz) : ""
        }
        AreaChart {
          glideMs: panel.glideMs
          width: parent.width - cpuRing.width - 12
          height: 88 + panel.chartBonus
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
        values: panel.s ? panel.s.cpu.cores : []
        okColor: panel.pal.blue
        warnColor: panel.pal.warn
        badColor: panel.pal.bad
        trackColor: panel.pal.faint
        labelColor: panel.pal.muted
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

    // ------------------------------------------------------------------ gpu
    Card {
      id: gpuCard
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
          width: 88; height: 88
          anchors.verticalCenter: parent.verticalCenter
          value: gpuCard.g && gpuCard.g.util !== null ? gpuCard.g.util : 0
          color: Fmt.loadColor(value, panel.pal.magenta, panel.pal.warn, panel.pal.bad)
          textColor: panel.pal.bright
          captionColor: panel.pal.muted
          trackColor: panel.pal.faint
          caption: gpuCard.g ? Fmt.mhz(gpuCard.g.freqMhz) : ""
        }
        AreaChart {
          glideMs: panel.glideMs
          width: parent.width - gpuRing.width - 12
          height: 88 + panel.chartBonus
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

    // --------------------------------------------------------------- memory
    Card {
      id: memCard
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
          width: 88; height: 88
          anchors.verticalCenter: parent.verticalCenter
          value: memCard.m && memCard.m.total ? memCard.m.used / memCard.m.total * 100 : 0
          color: Fmt.loadColor(value, panel.pal.green, panel.pal.warn, panel.pal.bad)
          textColor: panel.pal.bright
          captionColor: panel.pal.muted
          trackColor: panel.pal.faint
          caption: memCard.m ? Fmt.bytes(memCard.usedShown) : ""
        }
        AreaChart {
          glideMs: panel.glideMs
          width: parent.width - memRing.width - 12
          height: 88 + panel.chartBonus
          series: [{ values: panel.h.mem || [], color: panel.pal.green }]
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

    // -------------------------------------------------------------- network
    Card {
      id: netCard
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

    // -------------------------------------------------------------- storage
    Card {
      id: diskCard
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
      headline: panel.s ? "R " + Fmt.ioRate(readShown) + " · W " + Fmt.ioRate(writeShown) : ""

      AreaChart {

        glideMs: panel.glideMs
        width: parent.width
        height: 60 + panel.chartBonus
        series: [
          { values: panel.h.read || [], color: panel.pal.cyan },
          { values: panel.h.write || [], color: panel.pal.orange }
        ]
        floorMax: 1048576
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

    }

    Column {
      id: colB
      x: panel.onRight ? 0 : panel.cardWidth + panel.gap
      Behavior on x { NumberAnimation { duration: panel.dur(520); easing.type: Easing.InOutCubic } }
      width: panel.cardWidth
      spacing: panel.gap
      onImplicitHeightChanged: panel.scheduleRelayout()

    // -------------------------------------------------------------- sensors
    Card {
      id: sensorCard
      readonly property var sn: panel.s ? panel.s.sensors : null
      visible: panel.cardOn("sensors") && !!(sn && (sn.fans.length || sn.temps.length || sn.powerW))
      pal: panel.pal
      order: 6
      ready: panel.ready
      icon: "\u{F050F}"
      title: strings.t("sensors")
      accent: panel.pal.red
      // Whole-machine draw: green while near idle, red close to the
      // supply's sustained ceiling.
      readonly property real watts: sn && sn.powerW ? sn.powerW : 0
      property real wattsShown: watts
      Behavior on wattsShown { Glide { span: panel.glideMs } }
      headlineIcon: watts > 0 ? "\u{F0241}" : ""
      headlineIconColor: panel.pal.yellow
      headlineValue: watts > 0 ? wattsShown.toFixed(1) + " W" : ""
      headlineValueColor: watts >= 150 ? panel.pal.red
        : watts >= 100 ? panel.pal.orange
        : watts >= 60 ? panel.pal.yellow
        : panel.pal.green
      headline: watts > 0 ? strings.t("systemPower") : ""

      // Persistent models so rows live across samples and their values can
      // glide; temperatures are keyed by sensor and slide when they reorder.
      ListModel { id: fanModel }
      ListModel { id: tempModel }

      function syncSensors() {
        var fans = sn ? sn.fans : []
        for (var i = 0; i < fans.length; i++) {
          var f = { label: String(fans[i].label), rpm: Number(fans[i].rpm) || 0, max: Number(fans[i].max) || 0 }
          if (i < fanModel.count) fanModel.set(i, f)
          else fanModel.append(f)
        }
        while (fanModel.count > fans.length) fanModel.remove(fanModel.count - 1)

        var temps = sn ? sn.temps : []
        for (var k = 0; k < temps.length; k++) {
          var t = temps[k]
          var key = String(t.key || (t.chip + "/" + t.part + "/" + k))
          var at = -1
          for (var j = k; j < tempModel.count; j++) {
            if (tempModel.get(j).key === key) { at = j; break }
          }
          var row = {
            key: key,
            label: strings.t("dev." + t.kind, t.chip) + (t.device ? " " + t.device : "") + (t.part ? " · " + t.part : ""),
            c: Number(t.c) || 0, warn: Number(t.warn) || 80, bad: Number(t.bad) || 95
          }
          if (at === -1) tempModel.insert(k, row)
          else {
            if (at !== k) tempModel.move(at, k, 1)
            tempModel.set(k, row)
          }
        }
        while (tempModel.count > temps.length) tempModel.remove(tempModel.count - 1)
      }

      Connections {
        target: panel.omasense
        function onRevisionChanged() { sensorCard.syncSensors() }
      }

      Repeater {
        model: fanModel

        Column {
          id: fanRow
          required property string label
          required property real rpm
          required property real max
          property real rpmShown: rpm
          Behavior on rpmShown { Glide { span: panel.glideMs } }
          width: parent.width
          spacing: 4

          Item {
            width: parent.width
            height: fanLabel.implicitHeight
            // The glyph's ink is not centred in its text box, so the turn
            // pivots on the middle of the ink, measured from the font.
            TextMetrics {
              id: fanInk
              font.family: Style.fontFamily
              font.pixelSize: Style.font.caption + 2
              text: "\u{F0210}"
            }
            Item {
              id: fanSlot
              anchors.verticalCenter: parent.verticalCenter
              width: Math.ceil(fanInk.tightBoundingRect.width) + 2
              height: fanLabel.implicitHeight
              PlainText {
                id: fanIcon
                // Place the ink's centre on the slot's centre.
                x: fanSlot.width / 2 - (fanInk.tightBoundingRect.x + fanInk.tightBoundingRect.width / 2)
                y: fanSlot.height / 2 - (baselineOffset + fanInk.tightBoundingRect.y + fanInk.tightBoundingRect.height / 2)
                text: "\u{F0210}"
                color: panel.pal.text
                font.pixelSize: Style.font.caption + 2
                elide: Text.ElideNone
                transform: Rotation {
                  id: fanTurn
                  origin.x: fanInk.tightBoundingRect.x + fanInk.tightBoundingRect.width / 2
                  origin.y: fanIcon.baselineOffset + fanInk.tightBoundingRect.y + fanInk.tightBoundingRect.height / 2
                }
                // A turn a second per 1000 RPM, following the gliding reading
                // so speed changes ease in.
                FrameAnimation {
                  running: panel.animate && fanRow.rpmShown > 0 && fanIcon.visible
                  onTriggered: fanTurn.angle = (fanTurn.angle + 360 * fanRow.rpmShown / 1000 * frameTime) % 360
                }
              }
            }
            PlainText {
              id: fanLabel
              anchors.left: fanSlot.right
              anchors.leftMargin: 4
              text: fanRow.label
              color: panel.pal.text
              font.pixelSize: Style.font.caption + 2
            }
            PlainText {
              anchors.right: parent.right
              text: Math.round(fanRow.rpmShown) + " RPM"
              color: panel.pal.muted
              font.pixelSize: Style.font.caption + 2
            }
          }
          MeterBar {
            glideMs: panel.glideMs
            width: parent.width
            value: fanRow.max ? fanRow.rpm / fanRow.max : 0
            color: panel.pal.cyan
            trackColor: panel.pal.faint
          }
        }
      }

      ListView {
        id: tempList
        width: parent.width
        // Same rhythm as before: a text line, 4 px of air, 2 px between rows.
        FontMetrics { id: tempFm; font.family: Style.fontFamily; font.pixelSize: Style.font.caption + 2 }
        readonly property int rowHeight: Math.ceil(tempFm.height) + 6
        height: count * rowHeight
        interactive: false
        model: tempModel
        clip: false

        move: Transition {
          NumberAnimation { properties: "y"; duration: panel.dur(380); easing.type: Easing.OutExpo }
        }
        moveDisplaced: Transition {
          NumberAnimation { properties: "y"; duration: panel.dur(380); easing.type: Easing.OutExpo }
        }
        displaced: Transition {
          NumberAnimation { properties: "y"; duration: panel.dur(380); easing.type: Easing.OutExpo }
        }
        add: Transition {
          NumberAnimation { property: "opacity"; from: 0; to: 1; duration: panel.dur(220); easing.type: Easing.OutCubic }
        }
        remove: Transition {
          NumberAnimation { property: "opacity"; to: 0; duration: panel.dur(120) }
        }

        delegate: Item {
          id: tempItem
          required property string label
          required property real c
          required property real warn
          required property real bad
          property real cShown: c
          Behavior on cShown { Glide { span: panel.glideMs } }
          // Cool, medium, hot and critical, against the chip's own limits
          // (80 / 95 °C when it publishes none); cool is 30 °C below warm.
          readonly property color heat: c >= bad ? panel.pal.bad
                                      : c >= warn ? panel.pal.orange
                                      : c >= warn - 30 ? panel.pal.yellow
                                      : panel.pal.cyan
          width: tempList.width
          height: tempList.rowHeight

          PlainText {
            id: tempIcon
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "\u{F050F}"
            color: tempItem.heat
            font.pixelSize: Style.font.caption + 2
            elide: Text.ElideNone
            Behavior on color { ColorAnimation { duration: panel.dur(600) } }
          }
          PlainText {
            anchors.left: tempIcon.right
            anchors.leftMargin: 4
            anchors.right: tempValue.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            // "Ethernet 10G end0 · PHY": the device, then the sensor on it.
            text: tempItem.label
            color: panel.pal.text
            font.pixelSize: Style.font.caption + 2
          }
          PlainText {
            id: tempValue
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: Fmt.temp(tempItem.cShown)
            color: tempItem.heat
            font.pixelSize: Style.font.caption + 2
            font.bold: true
            elide: Text.ElideNone
            Behavior on color { ColorAnimation { duration: panel.dur(600) } }
          }
        }
      }
    }

    // ------------------------------------------------------------ processes
    Card {
      id: procCard
      visible: panel.cardOn("processes")
      pal: panel.pal
      order: 7
      ready: panel.ready
      icon: "\u{F0430}"
      title: strings.t("processes")
      accent: panel.pal.yellow
      headline: panel.s ? strings.t("procCount").arg(panel.s.procs.count) : ""

      // Rows are keyed by pid, so a process that climbs or drops slides to
      // its new place instead of the names swapping under fixed rows.
      readonly property int rowHeight: procList.rowHeight
      ListModel { id: procModel }

      function syncProcs() {
        var top = panel.s ? panel.s.procs.top.slice(0, panel.procRows) : []
        for (var i = 0; i < top.length; i++) {
          var p = top[i]
          var at = -1
          for (var j = i; j < procModel.count; j++) {
            if (procModel.get(j).pid === p.pid) { at = j; break }
          }
          var row = { pid: p.pid, name: String(p.name), cpu: Number(p.cpu) || 0, mem: Number(p.mem) || 0, memPct: Number(p.memPct) || 0 }
          if (at === -1) procModel.insert(i, row)
          else {
            if (at !== i) procModel.move(at, i, 1)
            procModel.set(i, row)
          }
        }
        while (procModel.count > top.length) procModel.remove(procModel.count - 1)
      }

      Connections {
        target: panel.omasense
        function onRevisionChanged() { procCard.syncProcs() }
      }

      Connections {
        target: panel
        function onProcRowsChanged() { procCard.syncProcs() }
      }

      ListView {
        id: procList
        width: parent.width
        readonly property int rowHeight: Math.round((Style.font.caption + 2) * 1.6) + 4
        height: count * rowHeight
        interactive: false
        model: procModel
        clip: false

        move: Transition {
          NumberAnimation { properties: "y"; duration: panel.dur(380); easing.type: Easing.OutExpo }
        }
        moveDisplaced: Transition {
          NumberAnimation { properties: "y"; duration: panel.dur(380); easing.type: Easing.OutExpo }
        }
        displaced: Transition {
          NumberAnimation { properties: "y"; duration: panel.dur(380); easing.type: Easing.OutExpo }
        }
        add: Transition {
          NumberAnimation { property: "opacity"; from: 0; to: 1; duration: panel.dur(220); easing.type: Easing.OutCubic }
          NumberAnimation { property: "x"; from: 10; to: 0; duration: panel.dur(320); easing.type: Easing.OutExpo }
        }
        remove: Transition {
          NumberAnimation { property: "opacity"; to: 0; duration: panel.dur(120) }
        }

        delegate: Item {
          id: procRow
          required property int pid
          required property string name
          required property real cpu
          required property real mem
          required property real memPct
          property real cpuShown: cpu
          Behavior on cpuShown { Glide { span: panel.glideMs } }
          width: procList.width
          height: procList.rowHeight

          PlainText {
            id: procName
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width * 0.33
            text: procRow.name
            color: panel.pal.text
            font.pixelSize: Style.font.caption + 2
          }
          // Bar, percentage and memory each keep their own column: the bar
          // stops short of the percentage, whatever its width.
          MeterBar {
            glideMs: panel.glideMs
            anchors.left: procName.right
            anchors.leftMargin: 8
            anchors.right: cpuText.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            height: 4
            value: Math.min(100, procRow.cpu) / 100
            color: Fmt.loadColor(procRow.cpu, panel.pal.yellow, panel.pal.orange, panel.pal.bad)
            trackColor: panel.pal.faint
          }
          PlainText {
            id: cpuText
            anchors.right: memText.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 54
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideNone
            // Small shares of a 12-core machine need the second decimal.
            text: Math.max(0, procRow.cpuShown).toFixed(procRow.cpuShown < 1 ? 2 : 1) + "%"
            color: panel.pal.text
            font.pixelSize: Style.font.caption + 2
            font.bold: true
          }
          PlainText {
            id: memText
            anchors.right: memPctText.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 64
            horizontalAlignment: Text.AlignRight
            text: Fmt.bytes(procRow.mem)
            color: panel.pal.muted
            font.pixelSize: Style.font.caption + 2
          }
          // Share of the machine's RAM.
          PlainText {
            id: memPctText
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 44
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideNone
            text: procRow.memPct.toFixed(procRow.memPct < 1 ? 2 : 1) + "%"
            color: panel.pal.muted
            font.pixelSize: Style.font.caption + 2
          }
        }
      }
    }

    // ------------------------------------------------------------- services
    Card {
      id: svcCard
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

      Column {
        width: parent.width
        spacing: 0

        Repeater {
          model: svcCard.sv ? svcCard.sv.list.slice(0, panel.svcRows) : []

          Item {
            required property var modelData
            width: parent.width
            height: svcCard.rowHeight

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

      PlainText {
        width: parent.width
        visible: !!(svcCard.sv && svcCard.sv.running > panel.svcRows)
        text: svcCard.sv ? strings.t("more").arg(svcCard.sv.running - panel.svcRows) : ""
        color: panel.pal.muted
        font.pixelSize: Style.font.caption + 2
      }
    }
    }
  }
}
