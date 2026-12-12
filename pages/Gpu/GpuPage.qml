import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../components"
import "../../PanelStub.js" as PanelStub
import "GpuLogic.js" as GpuLogic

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
  // The gpu slice of the reading, or null before the first successful poll.
  readonly property var g: stats ? stats.gpu : null

  GpuProbe {
    id: probe
    intervalSec: pageRoot.pp.pollSeconds > 0 ? pageRoot.pp.pollSeconds : 3
    active: pageRoot.visible && pageRoot.pp.opened === true
  }

          width: parent.width
          spacing: Style.space(8)
          visible: pageRoot.pp.tab === 3

          PanelSeparator { foreground: pageRoot.pp.foreground }

          PanelSectionHeader {
            text: strings.t("panel.gpu")
            foreground: pageRoot.pp.foreground
            fontFamily: pageRoot.pp.fontFamily
          }

          // The four meter cards sit two to a row: usage / frequency, then
          // temperature / vram. When one card of a pair is missing its
          // partner takes the full width instead of leaving a half-row gap.
          Row {
            width: parent.width
            spacing: Style.space(6)

            readonly property real cellWidth: (width - spacing) / 2

            CardBox {
                panel: panel
              width: parent.width
              visible: pageRoot.g !== null && pageRoot.g.usage !== null

              Meter {
                  panel: panel
                label: strings.t("panel.usage")
                value: pageRoot.g && pageRoot.g.usage !== null ? pageRoot.pp.percent(pageRoot.g.usage) : ""
                fraction: fill(pageRoot.g ? pageRoot.g.usage : null, 100)
              }
            }

            CardBox {
                panel: panel
              width: visible
                ? (pageRoot.g !== null && pageRoot.g.usage !== null ? parent.cellWidth : parent.width)
                : 0
              visible: pageRoot.g !== null && pageRoot.g.freqCur !== null

              Meter {
                  panel: panel
                label: strings.t("panel.frequency")
                value: pageRoot.g && pageRoot.g.freqCur !== null
                  ? numbered(pageRoot.g.freqCur, 0)
                    + (pageRoot.g.freqMax !== null ? " / " + numbered(pageRoot.g.freqMax, 0) : "") + " MHz"
                  : ""
                fraction: fill(pageRoot.g ? pageRoot.g.freqCur : null, pageRoot.g && pageRoot.g.freqMax !== null ? pageRoot.g.freqMax : 1)
              }
            }
          }

          Row {
            width: parent.width
            spacing: Style.space(6)

            readonly property real cellWidth: (width - spacing) / 2

            CardBox {
                panel: panel
              width: visible
                ? (pageRoot.g !== null && pageRoot.g.temp !== null ? parent.cellWidth : parent.width)
                : 0
              visible: pageRoot.g !== null && pageRoot.g.temp !== null

              Meter {
                  panel: panel
                label: strings.t("panel.temperature")
                value: pageRoot.g && pageRoot.g.temp !== null ? pageRoot.pp.celsius(pageRoot.g.temp) : ""
                fraction: fill(pageRoot.g ? pageRoot.g.temp : null, 100)
                fillColor: heatColor(pageRoot.g ? pageRoot.g.temp : null, 80, 90)
              }
            }

            CardBox {
                panel: panel
              width: visible
                ? (pageRoot.g !== null && pageRoot.g.temp !== null ? parent.cellWidth : parent.width)
                : 0
              visible: pageRoot.g !== null && pageRoot.g.vramTotal !== null

              Meter {
                  panel: panel
                label: strings.t("panel.vram")
                value: vramText()
                fraction: pageRoot.g && pageRoot.g.vramUsed !== null && pageRoot.g.vramTotal
                  ? fill(pageRoot.g.vramUsed, pageRoot.g.vramTotal) : 0
              }
            }
          }

          // The identification and the readings without a bar, in one card at
          // the foot of the page: the no-GPU note or the model name, then the
          // power draw and its two limits.
          CardBox {
              panel: panel
            width: parent.width

            Text {
              textFormat: Text.PlainText
              visible: pageRoot.stats === null || pageRoot.g === null || pageRoot.g.name === ""
              text: strings.t("panel.noGpu")
              color: Commons.Util.alpha(pageRoot.pp.foreground, 0.6)
              font.family: pageRoot.pp.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
              width: parent.width
            }

            Text {
              textFormat: Text.PlainText
              visible: pageRoot.g !== null && pageRoot.g.name !== ""
              text: pageRoot.g ? pageRoot.g.name : ""
              color: Commons.Util.alpha(pageRoot.pp.foreground, 0.75)
              font.family: pageRoot.pp.fontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
              width: parent.width
            }

            StatRow {
                panel: panel
              visible: pageRoot.g !== null && pageRoot.g.power !== null
              label: strings.t("panel.power")
              value: pageRoot.g && pageRoot.g.power !== null ? watts(pageRoot.g.power) : ""
            }

            StatRow {
                panel: panel
              visible: pageRoot.stats !== null && pageRoot.g !== null
                && (pageRoot.g.powerDefLimit !== null || pageRoot.g.powerMaxLimit !== null)
              label: strings.t("panel.powerLimits")
              value: pageRoot.g
                ? strings.t("values.powerLimits")
                    .arg(pageRoot.g.powerDefLimit !== null ? numbered(pageRoot.g.powerDefLimit, 0) : "\u2014")
                    .arg(pageRoot.g.powerMaxLimit !== null ? numbered(pageRoot.g.powerMaxLimit, 0) : "\u2014")
                : ""
            }
          }

          function vramText() {
            return GpuLogic.vramText(pageRoot.stats, pageRoot.pp, strings)
          }
        }
