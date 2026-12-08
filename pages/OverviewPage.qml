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
  readonly property bool netFallbackVisible: !pp.net || !pp.net.interfaces || pp.net.interfaces.length === 0
  readonly property string netFallbackValue: pp.rateKb(pp.net ? pp.net.rxKb : null) + " / "
    + pp.rateKb(pp.net ? pp.net.txKb : null)
  property bool ready: false
  Component.onCompleted: pageRoot.ready = true
          width: parent.width
          spacing: Style.space(8)
          visible: pp.tab === 0


          PanelSeparator { foreground: pp.foreground }

          PanelSectionHeader {
            text: strings.t("tab.overview")
            foreground: pp.foreground
            fontFamily: pp.fontFamily
          }

          // The processor and the GPU share one row, each in its own card.
          Row {
            width: parent.width
            spacing: Style.space(8)

            CardBox {
                id: cpuCard
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: pageRoot.ready && pp.cpu !== null

              Meter {
                  panel: panel
                label: strings.t("panel.cpu")
                value: pp.cpu && pp.cpu.usage !== null ? pp.percent(pp.cpu.usage) : ""
                split: pp.cpu && pp.cpu.temp !== null ? pp.degree(pp.cpu.temp) : ""
                fraction: fill(pp.cpu ? pp.cpu.usage : null, 100)
              }
            }

            CardBox {
                id: gpuCard
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: pageRoot.ready && pp.gpu !== null

              Meter {
                  panel: panel
                label: strings.t("panel.gpu")
                value: pp.gpu && pp.gpu.usage !== null ? pp.percent(pp.gpu.usage) : ""
                split: pp.gpu && pp.gpu.temp !== null ? pp.degree(pp.gpu.temp) : ""
                fraction: fill(pp.gpu ? pp.gpu.usage : null, 100)
              }
            }
          }

          // The two fans share a row as square tiles: the processor fan on the
          // left, the graphics fan on the right.
          Row {
            width: parent.width
            spacing: Style.space(8)
            visible: pp.fan !== null || pp.fan2 !== null

            TileCard {
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: pp.fan !== null
              label: fanMeterLabel(pp.fan, false)
                + (pp.fan ? " \u00b7 " + fanMeterMode(pp.fan) : "")
              value: pp.fan && typeof pp.fan.rpm === "number"
                ? numbered(pp.fan.rpm, 0) + " / " + numbered(pp.fanMaxRpm, 0) : ""
              fraction: pp.fan && typeof pp.fan.rpm === "number"
                ? Math.max(0, Math.min(1, pp.fan.rpm / pp.fanMaxRpm)) : 0
            }

            TileCard {
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: pp.fan2 !== null
              label: fanMeterLabel(pp.fan2, true)
                + (pp.fan2 ? " \u00b7 " + fanMeterMode(pp.fan2) : "")
              value: pp.fan2 && typeof pp.fan2.rpm === "number"
                ? numbered(pp.fan2.rpm, 0) + " / " + numbered(pp.fanMaxRpm, 0) : ""
              fraction: pp.fan2 && typeof pp.fan2.rpm === "number"
                ? Math.max(0, Math.min(1, pp.fan2.rpm / pp.fanMaxRpm)) : 0
            }
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: pageRoot.ready && pp.memory !== null

            Meter {
                panel: panel
              label: strings.t("panel.memory")
              value: pp.memory && pp.memory.usage !== null ? pp.percent(pp.memory.usage) : ""
              split: memoryText()
              fraction: fill(pp.memory ? pp.memory.usage : null, 100)
            }
          }

          // Every physical drive by name and size, with that drive's own
          // read / write rate. The filesystem usage lives on the disk page.
          Repeater {
            model: pp.disk && pp.disk.drives ? pp.disk.drives : []

            CardBox {
                panel: panel
              id: driveBlock
              required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var ioHistory: pp.driveIoHistory[driveBlock.modelData.name] || []

              readonly property var mount: pp.mountForDrive(modelData.name)

              // The usage meter, memory-style: used / total opposite the drive
              // name, the bar beneath it.
              Meter {
                  panel: panel
                width: parent.width
                label: driveBlock.modelData.name
                  + (driveBlock.modelData.sizeGb !== null ? " \u00b7 " + strings.t("values.gb").arg(numbered(driveBlock.modelData.sizeGb, 0)) : "")
                  + (driveBlock.modelData.tempC !== null && driveBlock.modelData.tempC !== undefined
                    ? " \u00b7 " + pp.celsius(driveBlock.modelData.tempC) : "")
                value: driveBlock.mount && driveBlock.mount.usedGb !== null && driveBlock.mount.totalGb !== null
                  ? strings.t("values.gbPair").arg(numbered(driveBlock.mount.usedGb, 1)).arg(numbered(driveBlock.mount.totalGb, 1))
                    + (driveBlock.mount.usage !== null ? " \u00b7 " + pp.percent(driveBlock.mount.usage) : "")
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
                  function(v) { return pp.rateMbAuto(v) },
                  function(v) { return pp.rateMbAuto(v) })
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
                colours: [pp.readColour, pp.writeColour]
                floor: 1
              }
            }
          }

          Repeater {
            model: pp.net && pp.net.interfaces ? pp.net.interfaces : []

            CardBox {
                panel: panel
              id: netBlock
              required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var netHistory: pp.netRateHistory[netBlock.modelData.name] || []

              StatRow {
                  panel: panel
                width: parent.width
                label: netBlock.modelData.name
                valueParts: ratePairParts(netBlock.modelData.rxKb, netBlock.modelData.txKb,
                  function(v) { return pp.rateKb(v) },
                  function(v) { return pp.rateKb(v) })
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
                colours: [pp.readColour, pp.writeColour]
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
