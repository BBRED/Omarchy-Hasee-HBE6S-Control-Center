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
          width: parent.width
          spacing: Style.space(8)
          visible: pp.tab === 4

          PanelSeparator { foreground: pp.foreground }

          PanelSectionHeader {
            text: strings.t("disk.title")
            foreground: pp.foreground
            fontFamily: pp.fontFamily
          }

          // One card per physical drive: usage bar, read / write rates and
          // the chart, the same shape the overview uses.
          Repeater {
            model: pp.disk && pp.disk.drives ? pp.disk.drives : []

            CardBox {
                panel: panel
              id: diskDriveBlock
              required property var modelData

              readonly property var ioHistory: pp.driveIoHistory[diskDriveBlock.modelData.name] || []
              readonly property var mount: pp.mountForDrive(modelData.name)

              Meter {
                  panel: panel
                width: parent.width
                label: diskDriveBlock.modelData.name
                  + (diskDriveBlock.modelData.sizeGb !== null ? " \u00b7 " + strings.t("values.gb").arg(numbered(diskDriveBlock.modelData.sizeGb, 0)) : "")
                  + (diskDriveBlock.modelData.tempC !== null && diskDriveBlock.modelData.tempC !== undefined
                    ? " \u00b7 " + pp.celsius(diskDriveBlock.modelData.tempC) : "")
                value: diskDriveBlock.mount && diskDriveBlock.mount.usedGb !== null && diskDriveBlock.mount.totalGb !== null
                  ? strings.t("values.gbPair").arg(numbered(diskDriveBlock.mount.usedGb, 1)).arg(numbered(diskDriveBlock.mount.totalGb, 1))
                    + (diskDriveBlock.mount.usage !== null ? " \u00b7 " + pp.percent(diskDriveBlock.mount.usage) : "")
                  : "\u2014"
                fraction: diskDriveBlock.mount && typeof diskDriveBlock.mount.usage === "number"
                  ? diskDriveBlock.mount.usage / 100 : 0
              }

              StatRow {
                  panel: panel
                width: parent.width
                valueParts: ratePairParts(diskDriveBlock.modelData.readMb, diskDriveBlock.modelData.writeMb,
                  function(v) { return pp.rateMbAuto(v) },
                  function(v) { return pp.rateMbAuto(v) })
              }

              LineChart {
                  panel: panel
                width: parent.width
                visible: diskDriveBlock.ioHistory.length > 1
                series: diskDriveBlock.ioHistory.length > 1
                  ? [diskDriveBlock.ioHistory.map(function(sample) { return sample[0] }),
                     diskDriveBlock.ioHistory.map(function(sample) { return sample[1] })]
                  : []
                colours: [pp.readColour, pp.writeColour]
                floor: 1
              }
            }
          }

        }
