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
          visible: pp.tab === 5

          PanelSeparator { foreground: pp.foreground }

          PanelSectionHeader {
            text: strings.t("net.title")
            foreground: pp.foreground
            fontFamily: pp.fontFamily
          }

          // Every source that is up, each with its own rates and chart.
          Repeater {
            model: pp.net && pp.net.interfaces ? pp.net.interfaces : []

            CardBox {
                panel: panel
              id: netPageBlock
              required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var netHistory: pp.netRateHistory[netPageBlock.modelData.name] || []

              StatRow {
                  panel: panel
                width: parent.width
                label: netPageBlock.modelData.name
                valueParts: ratePairParts(netPageBlock.modelData.rxKb, netPageBlock.modelData.txKb,
                  function(v) { return pp.rateKb(v) },
                  function(v) { return pp.rateKb(v) })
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
                colours: [pp.readColour, pp.writeColour]
                floor: 10
              }
            }
          }

          // Without an interface the totals still belong on screen.
          CardBox {
              panel: panel
            width: parent.width
            visible: !pp.net || !pp.net.interfaces || pp.net.interfaces.length === 0

            StatRow {
                panel: panel
              width: parent.width
              visible: !pp.net || !pp.net.interfaces || pp.net.interfaces.length === 0
              label: strings.t("net.down")
              value: pp.rateKb(pp.net ? pp.net.rxKb : null)
            }

            StatRow {
                panel: panel
              width: parent.width
              visible: !pp.net || !pp.net.interfaces || pp.net.interfaces.length === 0
              label: strings.t("net.up")
              value: pp.rateKb(pp.net ? pp.net.txKb : null)
            }
          }
        }
