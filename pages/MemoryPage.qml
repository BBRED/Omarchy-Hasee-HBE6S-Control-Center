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
          visible: panel.tab === 3

          PanelSeparator { foreground: panel.foreground }

          PanelSectionHeader {
            text: strings.t("panel.memory")
            foreground: panel.foreground
            fontFamily: panel.fontFamily
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: panel.memory !== null && panel.memory.usage !== null

            Meter {
                panel: panel
              visible: panel.memory !== null && panel.memory.usage !== null
              label: strings.t("panel.usage")
              value: panel.memory && panel.memory.usage !== null ? panel.percent(panel.memory.usage) : ""
              split: memoryText()
              fraction: fill(panel.memory ? panel.memory.usage : null, 100)
            }
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: panel.memory !== null && panel.memory.swapTotalGb !== null && panel.memory.swapTotalGb > 0

            Meter {
                panel: panel
              visible: panel.memory !== null && panel.memory.swapTotalGb !== null && panel.memory.swapTotalGb > 0
              label: strings.t("memory.swap")
              value: panel.memory !== null && panel.memory.swapUsedGb !== null ? strings.t("values.gbPair").arg(numbered(panel.memory.swapUsedGb, 1)).arg(numbered(panel.memory.swapTotalGb, 1)) : ""
              fraction: fill(panel.memory ? panel.memory.swapUsedGb : null, panel.memory && panel.memory.swapTotalGb ? panel.memory.swapTotalGb : 1)
              fillColor: heatColor(panel.memory ? panel.memory.swapUsage : null, 60, 85)
            }
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: panel.memory !== null && panel.memory.cachedGb !== null

            StatRow {
                panel: panel
              visible: panel.memory !== null && panel.memory.cachedGb !== null
              label: strings.t("memory.cached")
              value: panel.memory !== null && panel.memory.cachedGb !== null ? strings.t("values.gb").arg(numbered(panel.memory.cachedGb, 1)) : ""
            }
          }
        }
