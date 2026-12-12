import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../components"
import "../../PanelStub.js" as PanelStub
import "OverviewLogic.js" as OverviewLogic

        Column {
  id: pageRoot
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
  property var keyCatcher
  // Exposed to PanelContent: immediate refresh and read-failure state.
  property var probeRef: probe

  // The page's own slice of the machine, collected by its probe. Only groups
  // the page draws are sampled, and only while the page shows and the panel
  // is open.
  readonly property var stats: probe.stats

  // Charts read history kept on the page root: delegates are rebuilt each
  // poll, so the series cannot live on them.
  property var driveIoHistory: ({})
  property var netRateHistory: ({})

  OverviewProbe {
    id: probe
    intervalSec: pageRoot.pp.pollSeconds > 0 ? pageRoot.pp.pollSeconds : 3
    active: pageRoot.visible && pageRoot.panel !== null && pageRoot.panel.opened
    onStatsChanged: {
      var histories = OverviewLogic.updateHistories(pageRoot.stats, pageRoot.driveIoHistory, pageRoot.netRateHistory)
      pageRoot.driveIoHistory = histories.io
      pageRoot.netRateHistory = histories.net
    }
  }

  // Page-level bindings evaluated by the Column itself: they re-run when pp
  // switches from the creation-time stub to the real panel.
  readonly property bool netFallbackVisible: !pageRoot.stats || !pageRoot.stats.net || !pageRoot.stats.net.interfaces || pageRoot.stats.net.interfaces.length === 0
  readonly property string netFallbackValue: pageRoot.pp.rateKb(pageRoot.stats && pageRoot.stats.net ? pageRoot.stats.net.rxKb : null) + " / "
    + pageRoot.pp.rateKb(pageRoot.stats && pageRoot.stats.net ? pageRoot.stats.net.txKb : null)
  property bool ready: false
  Component.onCompleted: pageRoot.ready = true
          width: parent.width
          spacing: Style.space(8)
          visible: pageRoot.pp.tab === 0



          PanelSeparator { foreground: pageRoot.pp.foreground }

          PanelSectionHeader {
            text: strings.t("tab.overview")
            foreground: pageRoot.pp.foreground
            fontFamily: pageRoot.pp.fontFamily
          }

          // Processor and memory share the first row; the two GPUs share the
          // next one, integrated on the left and discrete on the right.
          Row {
            width: parent.width
            spacing: Style.space(8)

            CardBox {
                id: cpuCard
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: pageRoot.stats !== null && pageRoot.stats.cpu !== null
                && pageRoot.stats.cpu.usage !== null

              Meter {
                  panel: panel
                label: strings.t("panel.cpu")
                value: pageRoot.stats && pageRoot.stats.cpu && pageRoot.stats.cpu.usage !== null ? pageRoot.pp.percent(pageRoot.stats.cpu.usage) : ""
                split: pageRoot.stats && pageRoot.stats.cpu && pageRoot.stats.cpu.temp !== null ? pageRoot.pp.degree(pageRoot.stats.cpu.temp) : ""
                fraction: fill(pageRoot.stats && pageRoot.stats.cpu ? pageRoot.stats.cpu.usage : null, 100)
              }
            }

            CardBox {
                id: memCard
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: pageRoot.stats !== null && pageRoot.stats.memory !== null
                && pageRoot.stats.memory.usage !== null

              Meter {
                  panel: panel
                label: strings.t("panel.memory")
                value: pageRoot.stats && pageRoot.stats.memory && pageRoot.stats.memory.usage !== null ? pageRoot.pp.percent(pageRoot.stats.memory.usage) : ""
                split: memoryText()
                fraction: fill(pageRoot.stats && pageRoot.stats.memory ? pageRoot.stats.memory.usage : null, 100)
              }
            }
          }

          Row {
            width: parent.width
            spacing: Style.space(8)

            CardBox {
                id: igpuCard
                panel: panel
              width: visible && pageRoot.stats && pageRoot.stats.gpu
                ? (parent.width - parent.spacing) / 2 : parent.width
              visible: pageRoot.stats !== null && pageRoot.stats.igpu !== null

              Meter {
                  panel: panel
                label: strings.t("panel.igpu")
                value: pageRoot.stats && pageRoot.stats.igpu && pageRoot.stats.igpu.usage !== null ? pageRoot.pp.percent(pageRoot.stats.igpu.usage) : ""
                split: pageRoot.stats && pageRoot.stats.igpu && pageRoot.stats.igpu.temp !== null ? pageRoot.pp.degree(pageRoot.stats.igpu.temp) : ""
                fraction: fill(pageRoot.stats && pageRoot.stats.igpu ? pageRoot.stats.igpu.usage : null, 100)
                fillColor: heatColor(pageRoot.stats && pageRoot.stats.igpu ? pageRoot.stats.igpu.temp : null, 80, 90)
              }
            }

            CardBox {
                id: gpuCard
                panel: panel
              width: visible && pageRoot.stats && pageRoot.stats.igpu
                ? (parent.width - parent.spacing) / 2 : parent.width
              visible: pageRoot.stats !== null && pageRoot.stats.gpu !== null

              Meter {
                  panel: panel
                label: strings.t("panel.gpu")
                value: pageRoot.stats && pageRoot.stats.gpu && pageRoot.stats.gpu.usage !== null ? pageRoot.pp.percent(pageRoot.stats.gpu.usage) : ""
                split: pageRoot.stats && pageRoot.stats.gpu && pageRoot.stats.gpu.temp !== null ? pageRoot.pp.degree(pageRoot.stats.gpu.temp) : ""
                fraction: fill(pageRoot.stats && pageRoot.stats.gpu ? pageRoot.stats.gpu.usage : null, 100)
              }
            }
          }

          // The two fans share a row as square tiles: the processor fan on the
          // left, the graphics fan on the right.
          Row {
            width: parent.width
            spacing: Style.space(8)
            visible: pageRoot.stats !== null && (pageRoot.stats.fan !== null || pageRoot.stats.fan2 !== null)

            TileCard {
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: pageRoot.stats !== null && pageRoot.stats.fan !== null
              label: pageRoot.stats !== null ? fanMeterLabel(pageRoot.stats.fan, false)
                + (pageRoot.stats.fan ? " \u00b7 " + fanMeterMode(pageRoot.stats.fan) : "") : ""
              value: pageRoot.stats && pageRoot.stats.fan && typeof pageRoot.stats.fan.rpm === "number"
                ? numbered(pageRoot.stats.fan.rpm, 0) + " / " + numbered(pageRoot.pp.fanMaxRpm, 0) : ""
              fraction: pageRoot.stats && pageRoot.stats.fan && typeof pageRoot.stats.fan.rpm === "number"
                ? Math.max(0, Math.min(1, pageRoot.stats.fan.rpm / pageRoot.pp.fanMaxRpm)) : 0
            }

            TileCard {
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: pageRoot.stats !== null && pageRoot.stats.fan2 !== null
              label: pageRoot.stats !== null ? fanMeterLabel(pageRoot.stats.fan2, true)
                + (pageRoot.stats.fan2 ? " \u00b7 " + fanMeterMode(pageRoot.stats.fan2) : "") : ""
              value: pageRoot.stats && pageRoot.stats.fan2 && typeof pageRoot.stats.fan2.rpm === "number"
                ? numbered(pageRoot.stats.fan2.rpm, 0) + " / " + numbered(pageRoot.pp.fanMaxRpm, 0) : ""
              fraction: pageRoot.stats && pageRoot.stats.fan2 && typeof pageRoot.stats.fan2.rpm === "number"
                ? Math.max(0, Math.min(1, pageRoot.stats.fan2.rpm / pageRoot.pp.fanMaxRpm)) : 0
            }
          }

          // Every physical drive by name and size, with that drive's own
          // read / write rate. The filesystem usage lives on the disk page.
          // Two drives share a row; further drives wrap onto the next one.
          Grid {
            width: parent.width
            columns: 2
            spacing: Style.space(8)
            readonly property real cellWidth: (width - spacing) / 2

            Repeater {
              model: pageRoot.stats && pageRoot.stats.disk && pageRoot.stats.disk.drives ? pageRoot.stats.disk.drives : []

              CardBox {
                  panel: panel
                id: driveBlock
                width: parent.cellWidth
                required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var ioHistory: pageRoot.driveIoHistory[driveBlock.modelData.name] || []

              readonly property var mount: OverviewLogic.mountForDrive(pageRoot.stats, modelData.name)

              // The usage meter, memory-style: used / total opposite the drive
              // name, the bar beneath it.
              Meter {
                  panel: panel
                width: parent.width
                label: driveBlock.modelData.name
                  + (driveBlock.modelData.sizeGb !== null ? " \u00b7 " + strings.t("values.gb").arg(numbered(driveBlock.modelData.sizeGb, 0)) : "")
                  + (driveBlock.modelData.tempC !== null && driveBlock.modelData.tempC !== undefined
                    ? " \u00b7 " + pageRoot.pp.celsius(driveBlock.modelData.tempC) : "")
                value: driveBlock.mount && driveBlock.mount.usage !== null
                  ? pageRoot.pp.percent(driveBlock.mount.usage) : ""
                fraction: driveBlock.mount && typeof driveBlock.mount.usage === "number"
                  ? driveBlock.mount.usage / 100 : 0
              }

              // Used / total on its own row: two cards share a line, so the
              // meter's label and value must not fight for the same space.
              StatRow {
                  panel: panel
                width: parent.width
                label: driveBlock.mount && driveBlock.mount.usedGb !== null && driveBlock.mount.totalGb !== null
                  ? strings.t("values.gbPair").arg(numbered(driveBlock.mount.usedGb, 1)).arg(numbered(driveBlock.mount.totalGb, 1))
                  : ""
              }

              // This drive's own read and write rates with coloured arrows:
              // read green, write amber, matching the chart below.
              StatRow {
                  panel: panel
                width: parent.width
                valueParts: ratePairParts(driveBlock.modelData.readMb, driveBlock.modelData.writeMb,
                  function(v) { return pageRoot.pp.rateMbAuto(v) },
                  function(v) { return pageRoot.pp.rateMbAuto(v) })
              }

              // Read (green) and write (amber) over the last samples.
                LineChart {
                    panel: panel
                  width: parent.width
                  visible: driveBlock.ioHistory.length > 1
                  series: driveBlock.ioHistory.length > 1
                    ? [driveBlock.ioHistory.map(function(sample) { return sample[0] }),
                       driveBlock.ioHistory.map(function(sample) { return sample[1] })]
                    : []
                  colours: [pageRoot.pp.readColour, pageRoot.pp.writeColour]
                  floor: 1
                }
              }
            }
          }

          Repeater {
            model: pageRoot.stats && pageRoot.stats.net && pageRoot.stats.net.interfaces ? pageRoot.stats.net.interfaces : []

            CardBox {
                panel: panel
              id: netBlock
              required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var netHistory: pageRoot.netRateHistory[netBlock.modelData.name] || []

              StatRow {
                  panel: panel
                width: parent.width
                label: netBlock.modelData.name
                valueParts: ratePairParts(netBlock.modelData.rxKb, netBlock.modelData.txKb,
                  function(v) { return pageRoot.pp.rateKb(v) },
                  function(v) { return pageRoot.pp.rateKb(v) })
              }

              // Download (green) and upload (amber) over the last samples.
              LineChart {
                  panel: panel
                width: parent.width
                visible: netBlock.netHistory.length > 1
                series: netBlock.netHistory.length > 1
                  ? [netBlock.netHistory.map(function(sample) { return sample[0] }),
                     netBlock.netHistory.map(function(sample) { return sample[1] })]
                  : []
                colours: [pageRoot.pp.readColour, pageRoot.pp.writeColour]
                floor: 10
              }
            }
          }

          StatRow {
              panel: panel
            visible: pageRoot.netFallbackVisible
            label: strings.t("net.down") + " / " + strings.t("net.up")
            value: pageRoot.netFallbackValue
          }

          // The whole-machine draw closes the overview.
          CardBox {
              panel: panel
            width: parent.width
            visible: systemPowerText() !== ""

            StatRow {
                panel: panel
              width: parent.width
              label: strings.t("overview.power")
              value: systemPowerText()
            }
          }
        }
