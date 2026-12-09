import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../components"
import "../PanelStub.js" as PanelStub

        Column {
  id: pageRoot
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
  property var keyCatcher

  // Page-level bindings evaluated by the Column itself: they re-run when pp
  // switches from the creation-time stub to the real panel.
  readonly property bool netFallbackVisible: !pageRoot.pp.net || !pageRoot.pp.net.interfaces || pageRoot.pp.net.interfaces.length === 0
  readonly property string netFallbackValue: pageRoot.pp.rateKb(pageRoot.pp.net ? pageRoot.pp.net.rxKb : null) + " / "
    + pageRoot.pp.rateKb(pageRoot.pp.net ? pageRoot.pp.net.txKb : null)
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

          // The processor and the GPU share one row, each in its own card.
          Row {
            width: parent.width
            spacing: Style.space(8)

            CardBox {
                id: cpuCard
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: pageRoot.pp.cpu !== null

              Meter {
                  panel: panel
                label: strings.t("panel.cpu")
                value: pageRoot.pp.cpu && pageRoot.pp.cpu.usage !== null ? pageRoot.pp.percent(pageRoot.pp.cpu.usage) : ""
                split: pageRoot.pp.cpu && pageRoot.pp.cpu.temp !== null ? pageRoot.pp.degree(pageRoot.pp.cpu.temp) : ""
                fraction: fill(pageRoot.pp.cpu ? pageRoot.pp.cpu.usage : null, 100)
              }
            }

            CardBox {
                id: gpuCard
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: pageRoot.pp.gpu !== null

              Meter {
                  panel: panel
                label: strings.t("panel.gpu")
                value: pageRoot.pp.gpu && pageRoot.pp.gpu.usage !== null ? pageRoot.pp.percent(pageRoot.pp.gpu.usage) : ""
                split: pageRoot.pp.gpu && pageRoot.pp.gpu.temp !== null ? pageRoot.pp.degree(pageRoot.pp.gpu.temp) : ""
                fraction: fill(pageRoot.pp.gpu ? pageRoot.pp.gpu.usage : null, 100)
              }
            }
          }

          // The two fans share a row as square tiles: the processor fan on the
          // left, the graphics fan on the right.
          Row {
            width: parent.width
            spacing: Style.space(8)
            visible: pageRoot.pp.fan !== null || pageRoot.pp.fan2 !== null

            TileCard {
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: pageRoot.pp.fan !== null
              label: fanMeterLabel(pageRoot.pp.fan, false)
                + (pageRoot.pp.fan ? " \u00b7 " + fanMeterMode(pageRoot.pp.fan) : "")
              value: pageRoot.pp.fan && typeof pageRoot.pp.fan.rpm === "number"
                ? numbered(pageRoot.pp.fan.rpm, 0) + " / " + numbered(pageRoot.pp.fanMaxRpm, 0) : ""
              fraction: pageRoot.pp.fan && typeof pageRoot.pp.fan.rpm === "number"
                ? Math.max(0, Math.min(1, pageRoot.pp.fan.rpm / pageRoot.pp.fanMaxRpm)) : 0
            }

            TileCard {
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: pageRoot.pp.fan2 !== null
              label: fanMeterLabel(pageRoot.pp.fan2, true)
                + (pageRoot.pp.fan2 ? " \u00b7 " + fanMeterMode(pageRoot.pp.fan2) : "")
              value: pageRoot.pp.fan2 && typeof pageRoot.pp.fan2.rpm === "number"
                ? numbered(pageRoot.pp.fan2.rpm, 0) + " / " + numbered(pageRoot.pp.fanMaxRpm, 0) : ""
              fraction: pageRoot.pp.fan2 && typeof pageRoot.pp.fan2.rpm === "number"
                ? Math.max(0, Math.min(1, pageRoot.pp.fan2.rpm / pageRoot.pp.fanMaxRpm)) : 0
            }
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: pageRoot.pp.memory !== null

            Meter {
                panel: panel
              label: strings.t("panel.memory")
              value: pageRoot.pp.memory && pageRoot.pp.memory.usage !== null ? pageRoot.pp.percent(pageRoot.pp.memory.usage) : ""
              split: memoryText()
              fraction: fill(pageRoot.pp.memory ? pageRoot.pp.memory.usage : null, 100)
            }
          }

          // Every physical drive by name and size, with that drive's own
          // read / write rate. The filesystem usage lives on the disk page.
          Repeater {
            model: pageRoot.pp.disk && pageRoot.pp.disk.drives ? pageRoot.pp.disk.drives : []

            CardBox {
                panel: panel
              id: driveBlock
              required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var ioHistory: pageRoot.pp.driveIoHistory[driveBlock.modelData.name] || []

              readonly property var mount: pageRoot.pp.mountForDrive(modelData.name)

              // The usage meter, memory-style: used / total opposite the drive
              // name, the bar beneath it.
              Meter {
                  panel: panel
                width: parent.width
                label: driveBlock.modelData.name
                  + (driveBlock.modelData.sizeGb !== null ? " \u00b7 " + strings.t("values.gb").arg(numbered(driveBlock.modelData.sizeGb, 0)) : "")
                  + (driveBlock.modelData.tempC !== null && driveBlock.modelData.tempC !== undefined
                    ? " \u00b7 " + pageRoot.pp.celsius(driveBlock.modelData.tempC) : "")
                value: driveBlock.mount && driveBlock.mount.usedGb !== null && driveBlock.mount.totalGb !== null
                  ? strings.t("values.gbPair").arg(numbered(driveBlock.mount.usedGb, 1)).arg(numbered(driveBlock.mount.totalGb, 1))
                    + (driveBlock.mount.usage !== null ? " \u00b7 " + pageRoot.pp.percent(driveBlock.mount.usage) : "")
                  : "\u2014"
                fraction: driveBlock.mount && typeof driveBlock.mount.usage === "number"
                  ? driveBlock.mount.usage / 100 : 0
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

          Repeater {
            model: pageRoot.pp.net && pageRoot.pp.net.interfaces ? pageRoot.pp.net.interfaces : []

            CardBox {
                panel: panel
              id: netBlock
              required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var netHistory: pageRoot.pp.netRateHistory[netBlock.modelData.name] || []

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
