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
          visible: pp.tab === 2

          PanelSeparator { foreground: pp.foreground }

          PanelSectionHeader {
            text: strings.t("panel.gpu")
            foreground: pp.foreground
            fontFamily: pp.fontFamily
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
              visible: pp.gpu !== null && pp.gpu.usage !== null

              Meter {
                  panel: panel
                label: strings.t("panel.usage")
                value: pp.gpu && pp.gpu.usage !== null ? pp.percent(pp.gpu.usage) : ""
                fraction: fill(pp.gpu ? pp.gpu.usage : null, 100)
              }
            }

            CardBox {
                panel: panel
              width: visible
                ? (pp.gpu !== null && pp.gpu.usage !== null ? parent.cellWidth : parent.width)
                : 0
              visible: pp.gpu !== null && pp.gpu.freqCur !== null

              Meter {
                  panel: panel
                label: strings.t("panel.frequency")
                value: pp.gpu && pp.gpu.freqCur !== null
                  ? numbered(pp.gpu.freqCur, 0)
                    + (pp.gpu.freqMax !== null ? " / " + numbered(pp.gpu.freqMax, 0) : "") + " MHz"
                  : ""
                fraction: fill(pp.gpu ? pp.gpu.freqCur : null, pp.gpu && pp.gpu.freqMax !== null ? pp.gpu.freqMax : 1)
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
                ? (pp.gpu !== null && pp.gpu.temp !== null ? parent.cellWidth : parent.width)
                : 0
              visible: pp.gpu !== null && pp.gpu.temp !== null

              Meter {
                  panel: panel
                label: strings.t("panel.temperature")
                value: pp.gpu && pp.gpu.temp !== null ? pp.celsius(pp.gpu.temp) : ""
                fraction: fill(pp.gpu ? pp.gpu.temp : null, 100)
                fillColor: heatColor(pp.gpu ? pp.gpu.temp : null, 80, 90)
              }
            }

            CardBox {
                panel: panel
              width: visible
                ? (pp.gpu !== null && pp.gpu.temp !== null ? parent.cellWidth : parent.width)
                : 0
              visible: pp.gpu !== null && pp.gpu.vramTotal !== null

              Meter {
                  panel: panel
                label: strings.t("panel.vram")
                value: vramText()
                fraction: pp.gpu && pp.gpu.vramUsed !== null && pp.gpu.vramTotal
                  ? fill(pp.gpu.vramUsed, pp.gpu.vramTotal) : 0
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
              visible: pp.gpu === null || pp.gpu.name === ""
              text: strings.t("panel.noGpu")
              color: Commons.Util.alpha(pp.foreground, 0.6)
              font.family: pp.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
              width: parent.width
            }

            Text {
              textFormat: Text.PlainText
              visible: pp.gpu !== null && pp.gpu.name !== ""
              text: pp.gpu ? pp.gpu.name : ""
              color: Commons.Util.alpha(pp.foreground, 0.75)
              font.family: pp.fontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
              width: parent.width
            }

            StatRow {
                panel: panel
              visible: pp.gpu !== null && pp.gpu.power !== null
              label: strings.t("panel.power")
              value: pp.gpu && pp.gpu.power !== null ? watts(pp.gpu.power) : ""
            }

            StatRow {
                panel: panel
              visible: pp.gpu !== null
                && (pp.gpu.powerDefLimit !== null || pp.gpu.powerMaxLimit !== null)
              label: strings.t("panel.powerLimits")
              value: pp.gpu
                ? strings.t("values.powerLimits")
                    .arg(pp.gpu.powerDefLimit !== null ? numbered(pp.gpu.powerDefLimit, 0) : "\u2014")
                    .arg(pp.gpu.powerMaxLimit !== null ? numbered(pp.gpu.powerMaxLimit, 0) : "\u2014")
                : ""
            }
          }
        }
