import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../components"
import "../../PanelStub.js" as PanelStub
import "MemoryLogic.js" as MemoryLogic

        Column {
  id: pageRoot
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
  property var keyCatcher
  // Exposed to PanelContent: immediate refresh and read-failure state.
  property var probeRef: probe

  // Page-owned collector: this page's slice of the machine, sampled only
  // while the page is visible and the panel is open.
  readonly property var stats: probe.stats

  // The memory slice of the reading, or null before the first successful poll.
  readonly property var m: stats ? stats.memory : null

  MemoryProbe {
    id: probe
    intervalSec: pageRoot.pp.pollSeconds > 0 ? pageRoot.pp.pollSeconds : 3
    active: pageRoot.visible && pageRoot.pp.opened === true
  }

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
            visible: pageRoot.m !== null && pageRoot.m.usage !== null

            Meter {
                panel: panel
              visible: pageRoot.m !== null && pageRoot.m.usage !== null
              label: strings.t("panel.usage")
              value: pageRoot.m && pageRoot.m.usage !== null ? pageRoot.pp.percent(pageRoot.m.usage) : ""
              split: memoryText()
              fraction: fill(pageRoot.m ? pageRoot.m.usage : null, 100)
            }
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: pageRoot.m !== null && pageRoot.m.swapTotalGb !== null && pageRoot.m.swapTotalGb > 0

            Meter {
                panel: panel
              visible: pageRoot.m !== null && pageRoot.m.swapTotalGb !== null && pageRoot.m.swapTotalGb > 0
              label: strings.t("memory.swap")
              value: pageRoot.m !== null && pageRoot.m.swapUsedGb !== null ? strings.t("values.gbPair").arg(numbered(pageRoot.m.swapUsedGb, 1)).arg(numbered(pageRoot.m.swapTotalGb, 1)) : ""
              fraction: fill(pageRoot.m ? pageRoot.m.swapUsedGb : null, pageRoot.m && pageRoot.m.swapTotalGb ? pageRoot.m.swapTotalGb : 1)
              fillColor: heatColor(pageRoot.m ? pageRoot.m.swapUsage : null, 60, 85)
            }
          }

          CardBox {
              panel: panel
            width: parent.width
            visible: pageRoot.m !== null && pageRoot.m.cachedGb !== null

            StatRow {
                panel: panel
              visible: pageRoot.m !== null && pageRoot.m.cachedGb !== null
              label: strings.t("memory.cached")
              value: pageRoot.m !== null && pageRoot.m.cachedGb !== null ? strings.t("values.gb").arg(numbered(pageRoot.m.cachedGb, 1)) : ""
            }
          }

          function memoryText() {
            return MemoryLogic.memoryText(pageRoot.stats, pageRoot.pp, strings)
          }
        }
