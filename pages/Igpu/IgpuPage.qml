import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../components"
import "../../PanelStub.js" as PanelStub

        Column {
  id: pageRoot
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
  property var keyCatcher
  // Exposed to PanelContent: immediate refresh and read-failure state.
  property var probeRef: probe

  // Page-owned collector: the root bridge's iGPU counters are read only while
  // this page is visible and the panel is open.
  readonly property var stats: probe.stats
  readonly property var i: stats ? stats.igpu : null

  IgpuProbe {
    id: probe
    intervalSec: pageRoot.pp.pollSeconds > 0 ? pageRoot.pp.pollSeconds : 3
    active: pageRoot.visible && pageRoot.pp.opened === true
  }

          width: parent.width
          spacing: Style.space(8)
          visible: pageRoot.pp.tab === 2

          PanelSeparator { foreground: pageRoot.pp.foreground }

          PanelSectionHeader {
            text: strings.t("panel.igpu")
            foreground: pageRoot.pp.foreground
            fontFamily: pageRoot.pp.fontFamily
          }

          Text {
            textFormat: Text.PlainText
            visible: pageRoot.i === null
            text: strings.t("panel.noIgpu")
            color: Commons.Util.alpha(pageRoot.pp.foreground, 0.6)
            font.family: pageRoot.pp.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
            width: parent.width
          }

          // Usage and temperature are the two live gauges, drawn like the
          // discrete graphics page.
          Row {
            width: parent.width
            spacing: Style.space(6)

            readonly property real cellWidth: (width - spacing) / 2

            CardBox {
                panel: panel
              width: visible ? (pageRoot.i !== null && pageRoot.i.temp !== null ? parent.cellWidth : parent.width) : 0
              visible: pageRoot.i !== null && pageRoot.i.usage !== null

              Meter {
                  panel: panel
                label: strings.t("panel.usage")
                value: pageRoot.i && pageRoot.i.usage !== null
                  ? pageRoot.pp.percent(pageRoot.i.usage) : ""
                fraction: fill(pageRoot.i ? pageRoot.i.usage : null, 100)
              }
            }

            CardBox {
                panel: panel
              width: visible ? (pageRoot.i !== null && pageRoot.i.usage !== null ? parent.cellWidth : parent.width) : 0
              visible: pageRoot.i !== null && pageRoot.i.temp !== null

              Meter {
                  panel: panel
                label: strings.t("panel.temperature")
                value: pageRoot.i && pageRoot.i.temp !== null
                  ? pageRoot.pp.celsius(pageRoot.i.temp) : ""
                fraction: fill(pageRoot.i ? pageRoot.i.temp : null,
                  pageRoot.i && pageRoot.i.tempMax !== null ? pageRoot.i.tempMax : 100)
                fillColor: heatColor(pageRoot.i ? pageRoot.i.temp : null, 80, 90)
              }
            }
          }

          // Clocks get a bar because the iGPU publishes a real maximum.
          CardBox {
              panel: panel
            width: parent.width
            visible: pageRoot.i !== null && pageRoot.i.freq !== null

            Meter {
                panel: panel
              label: strings.t("panel.frequency")
              value: pageRoot.i && pageRoot.i.freq !== null
                ? numbered(pageRoot.i.freq, 0)
                  + (pageRoot.i.freqMax !== null
                    ? " / " + numbered(pageRoot.i.freqMax, 0) : "") + " MHz"
                : ""
              fraction: fill(pageRoot.i ? pageRoot.i.freq : null,
                pageRoot.i && pageRoot.i.freqMax !== null ? pageRoot.i.freqMax : 1)
            }
          }

          // These counters have no honest maximum to bar against: shared
          // system memory and connected outputs.
          CardBox {
              panel: panel
            width: parent.width
            visible: pageRoot.i !== null

            StatRow {
                panel: panel
              visible: pageRoot.i !== null && pageRoot.i.memUsedMb !== null
              label: strings.t("panel.igpuMemory")
              value: pageRoot.i && pageRoot.i.memUsedMb !== null
                ? numbered(pageRoot.i.memUsedMb, 0) + " MB" : ""
            }

            StatRow {
                panel: panel
              visible: pageRoot.i !== null && pageRoot.i.displays.length > 0
              label: strings.t("panel.displayOutputs")
              value: pageRoot.i ? pageRoot.i.displays.join(", ") : ""
            }

          }
        }
