import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../components"
import "../../PanelStub.js" as PanelStub
import "DiskLogic.js" as DiskLogic

        Column {
  id: pageRoot
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
  property var keyCatcher
  // Exposed to PanelContent: immediate refresh and read-failure state.
  property var probeRef: diskProbe

  // The page's own reading, fed by its collector below; page-specific data
  // reads come from here, `pp` stays for panel-level actions and style.
  property var stats: diskProbe.stats
  // Drive IO history kept on the root: delegates are rebuilt each poll.
  property var driveIoHistory: ({})

  DiskProbe {
    id: diskProbe
    active: pageRoot.visible && pageRoot.panel !== null && pageRoot.panel.opened
    intervalSec: pageRoot.pp.pollSeconds > 0 ? pageRoot.pp.pollSeconds : 3
    onStatsChanged: pageRoot.driveIoHistory = DiskLogic.appendIoHistory(
      pageRoot.driveIoHistory,
      pageRoot.stats && pageRoot.stats.disk && Array.isArray(pageRoot.stats.disk.drives)
        ? pageRoot.stats.disk.drives : [])
  }

          width: parent.width
          spacing: Style.space(8)
          visible: pageRoot.pp.tab === 4

          PanelSeparator { foreground: pageRoot.pp.foreground }

          PanelSectionHeader {
            text: strings.t("disk.title")
            foreground: pageRoot.pp.foreground
            fontFamily: pageRoot.pp.fontFamily
          }

          // One card per physical drive: usage bar, read / write rates and
          // the chart, the same shape the overview uses.
          Repeater {
            model: pageRoot.stats && pageRoot.stats.disk && pageRoot.stats.disk.drives ? pageRoot.stats.disk.drives : []

            CardBox {
                panel: panel
              id: diskDriveBlock
              required property var modelData

              readonly property var ioHistory: DiskLogic.ioHistory(pageRoot.driveIoHistory, diskDriveBlock.modelData.name)
              readonly property var mount: DiskLogic.mountForDrive(pageRoot.stats, modelData.name)

              Meter {
                  panel: panel
                width: parent.width
                label: diskDriveBlock.modelData.name
                  + (diskDriveBlock.modelData.sizeGb !== null ? " \u00b7 " + strings.t("values.gb").arg(numbered(diskDriveBlock.modelData.sizeGb, 0)) : "")
                  + (diskDriveBlock.modelData.tempC !== null && diskDriveBlock.modelData.tempC !== undefined
                    ? " \u00b7 " + pageRoot.pp.celsius(diskDriveBlock.modelData.tempC) : "")
                value: diskDriveBlock.mount && diskDriveBlock.mount.usedGb !== null && diskDriveBlock.mount.totalGb !== null
                  ? strings.t("values.gbPair").arg(numbered(diskDriveBlock.mount.usedGb, 1)).arg(numbered(diskDriveBlock.mount.totalGb, 1))
                    + (diskDriveBlock.mount.usage !== null ? " \u00b7 " + pageRoot.pp.percent(diskDriveBlock.mount.usage) : "")
                  : "\u2014"
                fraction: diskDriveBlock.mount && typeof diskDriveBlock.mount.usage === "number"
                  ? diskDriveBlock.mount.usage / 100 : 0
              }

              StatRow {
                  panel: panel
                width: parent.width
                valueParts: ratePairParts(diskDriveBlock.modelData.readMb, diskDriveBlock.modelData.writeMb,
                  function(v) { return pageRoot.pp.rateMbAuto(v) },
                  function(v) { return pageRoot.pp.rateMbAuto(v) })
              }

              LineChart {
                  panel: panel
                width: parent.width
                visible: diskDriveBlock.ioHistory.length > 1
                series: diskDriveBlock.ioHistory.length > 1
                  ? [diskDriveBlock.ioHistory.map(function(sample) { return sample[0] }),
                     diskDriveBlock.ioHistory.map(function(sample) { return sample[1] })]
                  : []
                colours: [pageRoot.pp.readColour, pageRoot.pp.writeColour]
                floor: 1
              }
            }
          }

        }
