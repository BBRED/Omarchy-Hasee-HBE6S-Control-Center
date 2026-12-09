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
          visible: pageRoot.pp.tab === 3

          PanelSeparator { foreground: pageRoot.pp.foreground }

          PanelSectionHeader {
            text: strings.t("panel.memory")
            foreground: pageRoot.pp.foreground
            fontFamily: pageRoot.pp.fontFamily
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: pageRoot.pp.memory !== null && pageRoot.pp.memory.usage !== null

            Meter {
                panel: panel
              visible: pageRoot.pp.memory !== null && pageRoot.pp.memory.usage !== null
              label: strings.t("panel.usage")
              value: pageRoot.pp.memory && pageRoot.pp.memory.usage !== null ? pageRoot.pp.percent(pageRoot.pp.memory.usage) : ""
              split: memoryText()
              fraction: fill(pageRoot.pp.memory ? pageRoot.pp.memory.usage : null, 100)
            }
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: pageRoot.pp.memory !== null && pageRoot.pp.memory.swapTotalGb !== null && pageRoot.pp.memory.swapTotalGb > 0

            Meter {
                panel: panel
              visible: pageRoot.pp.memory !== null && pageRoot.pp.memory.swapTotalGb !== null && pageRoot.pp.memory.swapTotalGb > 0
              label: strings.t("memory.swap")
              value: pageRoot.pp.memory !== null && pageRoot.pp.memory.swapUsedGb !== null ? strings.t("values.gbPair").arg(numbered(pageRoot.pp.memory.swapUsedGb, 1)).arg(numbered(pageRoot.pp.memory.swapTotalGb, 1)) : ""
              fraction: fill(pageRoot.pp.memory ? pageRoot.pp.memory.swapUsedGb : null, pageRoot.pp.memory && pageRoot.pp.memory.swapTotalGb ? pageRoot.pp.memory.swapTotalGb : 1)
              fillColor: heatColor(pageRoot.pp.memory ? pageRoot.pp.memory.swapUsage : null, 60, 85)
            }
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: pageRoot.pp.memory !== null && pageRoot.pp.memory.cachedGb !== null

            StatRow {
                panel: panel
              visible: pageRoot.pp.memory !== null && pageRoot.pp.memory.cachedGb !== null
              label: strings.t("memory.cached")
              value: pageRoot.pp.memory !== null && pageRoot.pp.memory.cachedGb !== null ? strings.t("values.gb").arg(numbered(pageRoot.pp.memory.cachedGb, 1)) : ""
            }
          }
        }
