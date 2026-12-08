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
          visible: pp.tab === 3

          PanelSeparator { foreground: pp.foreground }

          PanelSectionHeader {
            text: strings.t("panel.memory")
            foreground: pp.foreground
            fontFamily: pp.fontFamily
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: pp.memory !== null && pp.memory.usage !== null

            Meter {
                panel: panel
              visible: pp.memory !== null && pp.memory.usage !== null
              label: strings.t("panel.usage")
              value: pp.memory && pp.memory.usage !== null ? pp.percent(pp.memory.usage) : ""
              split: memoryText()
              fraction: fill(pp.memory ? pp.memory.usage : null, 100)
            }
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: pp.memory !== null && pp.memory.swapTotalGb !== null && pp.memory.swapTotalGb > 0

            Meter {
                panel: panel
              visible: pp.memory !== null && pp.memory.swapTotalGb !== null && pp.memory.swapTotalGb > 0
              label: strings.t("memory.swap")
              value: pp.memory !== null && pp.memory.swapUsedGb !== null ? strings.t("values.gbPair").arg(numbered(pp.memory.swapUsedGb, 1)).arg(numbered(pp.memory.swapTotalGb, 1)) : ""
              fraction: fill(pp.memory ? pp.memory.swapUsedGb : null, pp.memory && pp.memory.swapTotalGb ? pp.memory.swapTotalGb : 1)
              fillColor: heatColor(pp.memory ? pp.memory.swapUsage : null, 60, 85)
            }
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: pp.memory !== null && pp.memory.cachedGb !== null

            StatRow {
                panel: panel
              visible: pp.memory !== null && pp.memory.cachedGb !== null
              label: strings.t("memory.cached")
              value: pp.memory !== null && pp.memory.cachedGb !== null ? strings.t("values.gb").arg(numbered(pp.memory.cachedGb, 1)) : ""
            }
          }
        }
