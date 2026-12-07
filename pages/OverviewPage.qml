import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../components"

        Column {
  id: pageRoot
  property var panel
  property var keyCatcher
          width: parent.width
          spacing: Style.space(8)
          visible: panel.tab === 0

          PanelSeparator { foreground: panel.foreground }

          PanelSectionHeader {
            text: strings.t("tab.overview")
            foreground: panel.foreground
            fontFamily: panel.fontFamily
          }

          // The processor and the GPU share one row, each in its own card.
          Row {
            width: parent.width
            spacing: Style.space(8)

            CardBox {
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: panel.cpu !== null && panel.cpu.usage !== null

              Meter {
                  panel: panel
                label: strings.t("panel.cpu")
                value: panel.cpu && panel.cpu.usage !== null ? panel.percent(panel.cpu.usage) : ""
                split: panel.cpu && panel.cpu.temp !== null ? panel.degree(panel.cpu.temp) : ""
                fraction: fill(panel.cpu ? panel.cpu.usage : null, 100)
              }
            }

            CardBox {
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: panel.gpu !== null

              Meter {
                  panel: panel
                label: strings.t("panel.gpu")
                value: panel.gpu && panel.gpu.usage !== null ? panel.percent(panel.gpu.usage) : ""
                split: panel.gpu && panel.gpu.temp !== null ? panel.degree(panel.gpu.temp) : ""
                fraction: fill(panel.gpu ? panel.gpu.usage : null, 100)
              }
            }
          }

          // The two fans share a row as square tiles: the processor fan on the
          // left, the graphics fan on the right.
          Row {
            width: parent.width
            spacing: Style.space(8)
            visible: panel.fan !== null || panel.fan2 !== null

            TileCard {
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: panel.fan !== null
              label: fanMeterLabel(panel.fan, false)
                + (panel.fan ? " \u00b7 " + fanMeterMode(panel.fan) : "")
              value: panel.fan && typeof panel.fan.rpm === "number"
                ? numbered(panel.fan.rpm, 0) + " / " + numbered(panel.fanMaxRpm, 0) : ""
              fraction: panel.fan && typeof panel.fan.rpm === "number"
                ? Math.max(0, Math.min(1, panel.fan.rpm / panel.fanMaxRpm)) : 0
            }

            TileCard {
                panel: panel
              width: (parent.width - parent.spacing) / 2
              visible: panel.fan2 !== null
              label: fanMeterLabel(panel.fan2, true)
                + (panel.fan2 ? " \u00b7 " + fanMeterMode(panel.fan2) : "")
              value: panel.fan2 && typeof panel.fan2.rpm === "number"
                ? numbered(panel.fan2.rpm, 0) + " / " + numbered(panel.fanMaxRpm, 0) : ""
              fraction: panel.fan2 && typeof panel.fan2.rpm === "number"
                ? Math.max(0, Math.min(1, panel.fan2.rpm / panel.fanMaxRpm)) : 0
            }
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: panel.memory !== null && panel.memory.usage !== null

            Meter {
                panel: panel
              label: strings.t("panel.memory")
              value: panel.memory && panel.memory.usage !== null ? panel.percent(panel.memory.usage) : ""
              split: memoryText()
              fraction: fill(panel.memory ? panel.memory.usage : null, 100)
            }
          }

          // Every physical drive by name and size, with that drive's own
          // read / write rate. The filesystem usage lives on the disk page.
          Repeater {
            model: panel.disk && panel.disk.drives ? panel.disk.drives : []

            CardBox {
                panel: panel
              id: driveBlock
              required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var ioHistory: panel.driveIoHistory[driveBlock.modelData.name] || []

              readonly property var mount: panel.mountForDrive(modelData.name)

              // The usage meter, memory-style: used / total opposite the drive
              // name, the bar beneath it.
              Meter {
                  panel: panel
                width: parent.width
                label: driveBlock.modelData.name
                  + (driveBlock.modelData.sizeGb !== null ? " \u00b7 " + strings.t("values.gb").arg(numbered(driveBlock.modelData.sizeGb, 0)) : "")
                  + (driveBlock.modelData.tempC !== null && driveBlock.modelData.tempC !== undefined
                    ? " \u00b7 " + panel.celsius(driveBlock.modelData.tempC) : "")
                value: driveBlock.mount && driveBlock.mount.usedGb !== null && driveBlock.mount.totalGb !== null
                  ? strings.t("values.gbPair").arg(numbered(driveBlock.mount.usedGb, 1)).arg(numbered(driveBlock.mount.totalGb, 1))
                    + (driveBlock.mount.usage !== null ? " \u00b7 " + panel.percent(driveBlock.mount.usage) : "")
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
                  function(v) { return panel.rateMbAuto(v) },
                  function(v) { return panel.rateMbAuto(v) })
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
                colours: [panel.readColour, panel.writeColour]
                floor: 1
              }
            }
          }

          Repeater {
            model: panel.net && panel.net.interfaces ? panel.net.interfaces : []

            CardBox {
                panel: panel
              id: netBlock
              required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var netHistory: panel.netRateHistory[netBlock.modelData.name] || []

              StatRow {
                  panel: panel
                width: parent.width
                label: netBlock.modelData.name
                valueParts: ratePairParts(netBlock.modelData.rxKb, netBlock.modelData.txKb,
                  function(v) { return panel.rateKb(v) },
                  function(v) { return panel.rateKb(v) })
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
                colours: [panel.readColour, panel.writeColour]
                floor: 10
              }
            }
          }

          StatRow {
              panel: panel
            visible: !panel.net || !panel.net.interfaces || panel.net.interfaces.length === 0
            label: strings.t("net.down") + " / " + strings.t("net.up")
            value: panel.rateKb(panel.net ? panel.net.rxKb : null) + " / "
              + panel.rateKb(panel.net ? panel.net.txKb : null)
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
