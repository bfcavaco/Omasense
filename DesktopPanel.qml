import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "components"
import "components/Fmt.js" as Fmt

// The dashboard on one monitor: a layer-shell surface on the Bottom layer,
// above the wallpaper and below every window, pinned to a top corner. It
// respects the bar's exclusive zone, so it starts just under the bar.
PanelWindow {
  id: panel

  property var monitux: null
  property string screenName: ""
  readonly property var s: monitux ? monitux.sample : null
  readonly property var h: monitux ? monitux.history : ({})
  readonly property var pal: monitux ? monitux.pal : ({})
  readonly property bool ready: s !== null
  readonly property int cardWidth: 380
  readonly property int gap: 10
  readonly property int edge: 16

  visible: monitux ? monitux.showOn(screenName) : false
  color: "transparent"
  exclusionMode: ExclusionMode.Normal
  WlrLayershell.layer: WlrLayer.Bottom
  WlrLayershell.namespace: "bfcavaco-monitux"
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  anchors {
    top: true
    right: monitux && monitux.side === "right"
    left: monitux && monitux.side === "left"
  }
  margins {
    top: edge
    right: edge
    left: edge
  }

  implicitWidth: Math.max(cardWidth, flow.childrenRect.width)
  implicitHeight: Math.max(60, flow.childrenRect.height)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // One sample's worth of scroll takes exactly one interval (plus a hair,
  // so a sample arriving a little late never leaves the strip standing).
  // Live values glide for a little longer than one interval, so they are
  // always moving towards the latest sample and never sit still waiting.
  readonly property int glideMs: monitux ? monitux.interval * 1000 + 150 : 5150
  readonly property int slideMs: monitux ? monitux.interval * 1000 + 40 : 5040

  // Cards flow down the first column and wrap into a second one when the
  // screen runs out of height.
  Flow {
    id: flow
    flow: Flow.TopToBottom
    // The full screen height less the margins and room for a top bar.
    height: Math.max(400, (panel.screen ? panel.screen.height : 1440) - panel.edge * 2 - 48)
    spacing: panel.gap
    layoutDirection: panel.monitux && panel.monitux.side === "right" ? Qt.RightToLeft : Qt.LeftToRight
    width: panel.cardWidth * 2 + panel.gap
    // Right-to-left puts the first column against the screen edge; shift the
    // flow so its used columns start at the window's left edge.
    x: -childrenRect.x

    // ------------------------------------------------------------ overview
    Card {
      id: overview
      pal: panel.pal
      order: 0
      ready: panel.ready

      Item {
        width: parent.width
        height: hostCol.implicitHeight

        Column {
          id: hostCol
          width: parent.width - clockCol.width - 8
          spacing: 2

          PlainText {
            width: parent.width
            text: panel.s ? panel.s.host : "Monitux"
            color: panel.pal.bright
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

        Column {
          id: clockCol
          anchors.right: parent.right
          anchors.top: parent.top
          spacing: 2

          PlainText {
            anchors.right: parent.right
            text: strings.t("uptime")
            color: panel.pal.muted
            font.pixelSize: Style.font.caption + 2
          }
          PlainText {
            anchors.right: parent.right
            text: panel.s ? Fmt.uptime(panel.s.uptime) : "—"
            color: panel.pal.accent
            font.pixelSize: Style.font.subtitle + 2
            font.bold: true
          }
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
            model: panel.monitux ? panel.monitux.intervals : []
            Chip {
              required property var modelData
              pal: panel.pal
              text: modelData < 1 ? Math.round(modelData * 1000) + "ms" : modelData + "s"
              selected: panel.monitux.interval === modelData
              onClicked: panel.monitux.updateSetting("interval", modelData)
            }
          }
        }

        Chip {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          pal: panel.pal
          text: panel.monitux && panel.monitux.side === "right" ? "\u{F10AA}" : "\u{F10AB}"
          onClicked: panel.monitux.updateSetting("side", panel.monitux.side === "right" ? "left" : "right")
        }
      }
    }

    // ------------------------------------------------------------------ cpu
    Card {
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
          height: 88
          series: [{ values: panel.h.cpu || [], color: panel.pal.blue }]
          fixedMax: 100
          capacity: panel.monitux ? panel.monitux.capacity - 1 : 60
          revision: panel.monitux ? panel.monitux.revision : 0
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

      Row {
        width: parent.width
        readonly property real cell: width / 3
        Stat {
          width: parent.cell
          label: strings.t("load")
          value: panel.s ? panel.s.cpu.load.map(function(v) { return v.toFixed(1) }).join(" ") : "—"
          labelColor: panel.pal.muted; valueColor: panel.pal.text
        }
        Stat {
          width: parent.cell
          label: strings.t("frequency")
          value: panel.s ? Fmt.mhz(panel.s.cpu.freqMhz) : "—"
          labelColor: panel.pal.muted; valueColor: panel.pal.text
        }
        Stat {
          width: parent.cell
          label: strings.t("tasks")
          value: panel.s ? panel.s.procs.count + " · " + panel.s.procs.threads : "—"
          labelColor: panel.pal.muted; valueColor: panel.pal.text
        }
      }
    }

    // ------------------------------------------------------------------ gpu
    Card {
      id: gpuCard
      visible: !!(panel.s && panel.s.gpu)
      pal: panel.pal
      order: 2
      ready: panel.ready
      icon: "\u{F08AE}"
      title: strings.t("gpu")
      accent: panel.pal.magenta
      headline: panel.s && panel.s.gpu ? panel.s.gpu.name : ""

      readonly property var g: panel.s && panel.s.gpu ? panel.s.gpu : null

      Row {
        width: parent.width
        spacing: 12

        Ring {

          glideMs: panel.glideMs
          id: gpuRing
          width: 88; height: 88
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
          height: 88
          series: [{ values: panel.h.gpu || [], color: panel.pal.magenta }]
          fixedMax: 100
          capacity: panel.monitux ? panel.monitux.capacity - 1 : 60
          revision: panel.monitux ? panel.monitux.revision : 0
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
          value: gpuStats.g && gpuStats.g.memTotal ? Fmt.bytes(gpuStats.g.memUsed) : "—"
          labelColor: panel.pal.muted; valueColor: panel.pal.text
        }
      }
    }

    // --------------------------------------------------------------- memory
    Card {
      id: memCard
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
          height: 88
          series: [{ values: panel.h.mem || [], color: panel.pal.green }]
          fixedMax: 100
          capacity: panel.monitux ? panel.monitux.capacity - 1 : 60
          revision: panel.monitux ? panel.monitux.revision : 0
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
        height: 76
        series: [
          { values: panel.h.rx || [], color: panel.pal.green },
          { values: panel.h.tx || [], color: panel.pal.blue }
        ]
        floorMax: 1250
        fillTop: 0.22
        capacity: panel.monitux ? panel.monitux.capacity - 1 : 60
        revision: panel.monitux ? panel.monitux.revision : 0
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
        height: 60
        series: [
          { values: panel.h.read || [], color: panel.pal.cyan },
          { values: panel.h.write || [], color: panel.pal.orange }
        ]
        floorMax: 1048576
        fillTop: 0.22
        capacity: panel.monitux ? panel.monitux.capacity - 1 : 60
        revision: panel.monitux ? panel.monitux.revision : 0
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

    // -------------------------------------------------------------- sensors
    Card {
      id: sensorCard
      readonly property var sn: panel.s ? panel.s.sensors : null
      visible: !!(sn && (sn.fans.length || sn.temps.length || sn.powerW))
      pal: panel.pal
      order: 6
      ready: panel.ready
      icon: "\u{F050F}"
      title: strings.t("sensors")
      accent: panel.pal.red
      headline: sn && sn.powerW ? strings.t("systemPower").arg(sn.powerW.toFixed(1)) : ""

      Repeater {
        model: sensorCard.sn ? sensorCard.sn.fans : []

        Column {
          required property var modelData
          width: parent.width
          spacing: 4

          Item {
            width: parent.width
            height: fanLabel.implicitHeight
            PlainText {
              id: fanLabel
              text: "\u{F0210} " + modelData.label
              color: panel.pal.text
              font.pixelSize: Style.font.caption + 2
            }
            PlainText {
              anchors.right: parent.right
              text: modelData.rpm + " RPM"
              color: panel.pal.muted
              font.pixelSize: Style.font.caption + 2
            }
          }
          MeterBar {
            glideMs: panel.glideMs
            width: parent.width
            value: modelData.max ? modelData.rpm / modelData.max : 0
            color: panel.pal.cyan
            trackColor: panel.pal.faint
          }
        }
      }

      Flow {
        width: parent.width
        spacing: 6

        Repeater {
          model: sensorCard.sn ? sensorCard.sn.temps : []

          Rectangle {
            required property var modelData
            width: tempRow.implicitWidth + 14
            height: tempRow.implicitHeight + 8
            radius: height / 2
            color: panel.pal.faint

            Row {
              id: tempRow
              anchors.centerIn: parent
              spacing: 6
              PlainText {
                text: modelData.label
                color: panel.pal.muted
                font.pixelSize: Style.font.caption + 2
                elide: Text.ElideNone
              }
              PlainText {
                text: Fmt.temp(modelData.c)
                color: Fmt.loadColor(modelData.c, panel.pal.text, panel.pal.warn, panel.pal.bad)
                font.pixelSize: Style.font.caption + 2
                font.bold: true
                elide: Text.ElideNone
              }
            }
          }
        }
      }
    }

    // ------------------------------------------------------------ processes
    Card {
      id: procCard
      pal: panel.pal
      order: 7
      ready: panel.ready
      icon: "\u{F0430}"
      title: strings.t("processes")
      accent: panel.pal.yellow
      headline: panel.s ? strings.t("procCount").arg(panel.s.procs.count) : ""

      // Rows are keyed by pid, so a process that climbs or drops slides to
      // its new place instead of the names swapping under fixed rows.
      ListModel { id: procModel }

      function syncProcs() {
        var top = panel.s ? panel.s.procs.top.slice(0, panel.monitux.compact ? 4 : 6) : []
        for (var i = 0; i < top.length; i++) {
          var p = top[i]
          var at = -1
          for (var j = i; j < procModel.count; j++) {
            if (procModel.get(j).pid === p.pid) { at = j; break }
          }
          var row = { pid: p.pid, name: String(p.name), cpu: Number(p.cpu) || 0, mem: Number(p.mem) || 0 }
          if (at === -1) procModel.insert(i, row)
          else {
            if (at !== i) procModel.move(at, i, 1)
            procModel.set(i, row)
          }
        }
        while (procModel.count > top.length) procModel.remove(procModel.count - 1)
      }

      Connections {
        target: panel.monitux
        function onRevisionChanged() { procCard.syncProcs() }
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
          NumberAnimation { properties: "y"; duration: Style.duration(380); easing.type: Easing.OutExpo }
        }
        moveDisplaced: Transition {
          NumberAnimation { properties: "y"; duration: Style.duration(380); easing.type: Easing.OutExpo }
        }
        displaced: Transition {
          NumberAnimation { properties: "y"; duration: Style.duration(380); easing.type: Easing.OutExpo }
        }
        add: Transition {
          NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Style.duration(220); easing.type: Easing.OutCubic }
          NumberAnimation { property: "x"; from: 10; to: 0; duration: Style.duration(320); easing.type: Easing.OutExpo }
        }
        remove: Transition {
          NumberAnimation { property: "opacity"; to: 0; duration: Style.duration(120) }
        }

        delegate: Item {
          id: procRow
          required property int pid
          required property string name
          required property real cpu
          required property real mem
          property real cpuShown: cpu
          Behavior on cpuShown { Glide { span: panel.glideMs } }
          width: procList.width
          height: procList.rowHeight

          PlainText {
            id: procName
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width * 0.38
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
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            width: 58
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideNone
            text: procRow.cpuShown.toFixed(1) + "%"
            color: panel.pal.text
            font.pixelSize: Style.font.caption + 2
            font.bold: true
          }
          PlainText {
            id: memText
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 74
            horizontalAlignment: Text.AlignRight
            text: Fmt.bytes(procRow.mem)
            color: panel.pal.muted
            font.pixelSize: Style.font.caption + 2
          }
        }
      }
    }

    // ------------------------------------------------------------- services
    Card {
      id: svcCard
      readonly property var sv: panel.s ? panel.s.services : null
      pal: panel.pal
      order: 8
      ready: panel.ready
      icon: "\u{F048B}"
      title: strings.t("services")
      accent: sv && sv.failed > 0 ? panel.pal.bad : panel.pal.green
      headline: sv ? strings.t("running").arg(sv.running) : ""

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

      Flow {
        width: parent.width
        spacing: 5
        visible: !panel.monitux.compact

        readonly property int limit: 18
        Repeater {
          model: svcCard.sv ? svcCard.sv.list.slice(0, parent.limit) : []

          Rectangle {
            required property var modelData
            width: Math.min(parent.width, svcName.implicitWidth + 14)
            height: svcName.implicitHeight + 6
            radius: height / 2
            color: panel.pal.faint
            border.width: 1
            border.color: modelData.user ? Qt.alpha(panel.pal.accent, 0.35) : "transparent"

            PlainText {
              id: svcName
              anchors.centerIn: parent
              width: Math.min(implicitWidth, parent.parent.width - 14)
              text: modelData.name
              color: panel.pal.text
              font.pixelSize: Style.font.caption + 2
            }
          }
        }
        PlainText {
          visible: svcCard.sv && svcCard.sv.running > parent.limit
          text: svcCard.sv ? strings.t("more").arg(svcCard.sv.running - parent.limit) : ""
          color: panel.pal.muted
          font.pixelSize: Style.font.caption + 2
          topPadding: 3
        }
      }
    }
  }
}
