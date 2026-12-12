import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../components"
import "../../PanelStub.js" as PanelStub
import "NetworkLogic.js" as NetworkLogic

        Column {
  id: pageRoot
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
  property var keyCatcher
  // Exposed to PanelContent: immediate refresh and read-failure state.
  property var probeRef: netProbe

  // The page's own reading, fed by its collector below; page-specific data
  // reads come from here, `pp` stays for panel-level actions and style.
  property var stats: netProbe.stats
  // Interface rate history kept on the root: delegates are rebuilt each poll.
  property var netRateHistory: ({})

  NetworkProbe {
    id: netProbe
    active: pageRoot.visible && pageRoot.panel !== null && pageRoot.panel.opened
    intervalSec: pageRoot.pp.pollSeconds > 0 ? pageRoot.pp.pollSeconds : 3
    onStatsChanged: pageRoot.netRateHistory = NetworkLogic.appendRateHistory(
      pageRoot.netRateHistory,
      pageRoot.stats && pageRoot.stats.net && Array.isArray(pageRoot.stats.net.interfaces)
        ? pageRoot.stats.net.interfaces : [])
  }

          width: parent.width
          spacing: Style.space(8)
          visible: pageRoot.pp.tab === 6

          PanelSeparator { foreground: pageRoot.pp.foreground }

          PanelSectionHeader {
            text: strings.t("net.title")
            foreground: pageRoot.pp.foreground
            fontFamily: pageRoot.pp.fontFamily
          }

          // Every source that is up, each with its own rates and chart.
          Repeater {
            model: pageRoot.stats && pageRoot.stats.net && pageRoot.stats.net.interfaces ? pageRoot.stats.net.interfaces : []

            CardBox {
                panel: panel
              id: netPageBlock
              required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var netHistory: NetworkLogic.rateHistory(pageRoot.netRateHistory, netPageBlock.modelData.name)

              StatRow {
                  panel: panel
                width: parent.width
                label: netPageBlock.modelData.name
                valueParts: ratePairParts(netPageBlock.modelData.rxKb, netPageBlock.modelData.txKb,
                  function(v) { return pageRoot.pp.rateKb(v) },
                  function(v) { return pageRoot.pp.rateKb(v) })
              }

              // Download (green) and upload (amber) over the last samples.
              LineChart {
                  panel: panel
                width: parent.width
                visible: netPageBlock.netHistory.length > 1
                series: netPageBlock.netHistory.length > 1
                  ? [netPageBlock.netHistory.map(function(sample) { return sample[0] }),
                     netPageBlock.netHistory.map(function(sample) { return sample[1] })]
                  : []
                colours: [pageRoot.pp.readColour, pageRoot.pp.writeColour]
                floor: 10
              }
            }
          }

          // Without an interface the totals still belong on screen.
          CardBox {
              panel: panel
            width: parent.width
            visible: !pageRoot.stats || !pageRoot.stats.net || !pageRoot.stats.net.interfaces || pageRoot.stats.net.interfaces.length === 0

            StatRow {
                panel: panel
              width: parent.width
              visible: !pageRoot.stats || !pageRoot.stats.net || !pageRoot.stats.net.interfaces || pageRoot.stats.net.interfaces.length === 0
              label: strings.t("net.down")
              value: pageRoot.pp.rateKb(pageRoot.stats && pageRoot.stats.net ? pageRoot.stats.net.rxKb : null)
            }

            StatRow {
                panel: panel
              width: parent.width
              visible: !pageRoot.stats || !pageRoot.stats.net || !pageRoot.stats.net.interfaces || pageRoot.stats.net.interfaces.length === 0
              label: strings.t("net.up")
              value: pageRoot.pp.rateKb(pageRoot.stats && pageRoot.stats.net ? pageRoot.stats.net.txKb : null)
            }
          }
        }
