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
          visible: panel.tab === 5

          PanelSeparator { foreground: panel.foreground }

          PanelSectionHeader {
            text: strings.t("net.title")
            foreground: panel.foreground
            fontFamily: panel.fontFamily
          }

          // Every source that is up, each with its own rates and chart.
          Repeater {
            model: panel.net && panel.net.interfaces ? panel.net.interfaces : []

            CardBox {
                panel: panel
              id: netPageBlock
              required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var netHistory: panel.netRateHistory[netPageBlock.modelData.name] || []

              StatRow {
                  panel: panel
                width: parent.width
                label: netPageBlock.modelData.name
                valueParts: ratePairParts(netPageBlock.modelData.rxKb, netPageBlock.modelData.txKb,
                  function(v) { return panel.rateKb(v) },
                  function(v) { return panel.rateKb(v) })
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
                colours: [panel.readColour, panel.writeColour]
                floor: 10
              }
            }
          }

          // Without an interface the totals still belong on screen.
          CardBox {
              panel: panel
            width: parent.width
            visible: !panel.net || !panel.net.interfaces || panel.net.interfaces.length === 0

            StatRow {
                panel: panel
              width: parent.width
              visible: !panel.net || !panel.net.interfaces || panel.net.interfaces.length === 0
              label: strings.t("net.down")
              value: panel.rateKb(panel.net ? panel.net.rxKb : null)
            }

            StatRow {
                panel: panel
              width: parent.width
              visible: !panel.net || !panel.net.interfaces || panel.net.interfaces.length === 0
              label: strings.t("net.up")
              value: panel.rateKb(panel.net ? panel.net.txKb : null)
            }
          }
        }
