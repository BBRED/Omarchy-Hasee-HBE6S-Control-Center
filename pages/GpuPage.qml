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
          visible: panel.tab === 2

          PanelSeparator { foreground: panel.foreground }

          PanelSectionHeader {
            text: strings.t("panel.gpu")
            foreground: panel.foreground
            fontFamily: panel.fontFamily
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
              visible: panel.gpu !== null && panel.gpu.usage !== null

              Meter {
                  panel: panel
                label: strings.t("panel.usage")
                value: panel.gpu && panel.gpu.usage !== null ? panel.percent(panel.gpu.usage) : ""
                fraction: fill(panel.gpu ? panel.gpu.usage : null, 100)
              }
            }

            CardBox {
                panel: panel
              width: visible
                ? (panel.gpu !== null && panel.gpu.usage !== null ? parent.cellWidth : parent.width)
                : 0
              visible: panel.gpu !== null && panel.gpu.freqCur !== null

              Meter {
                  panel: panel
                label: strings.t("panel.frequency")
                value: panel.gpu && panel.gpu.freqCur !== null
                  ? numbered(panel.gpu.freqCur, 0)
                    + (panel.gpu.freqMax !== null ? " / " + numbered(panel.gpu.freqMax, 0) : "") + " MHz"
                  : ""
                fraction: fill(panel.gpu ? panel.gpu.freqCur : null, panel.gpu && panel.gpu.freqMax !== null ? panel.gpu.freqMax : 1)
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
                ? (panel.gpu !== null && panel.gpu.temp !== null ? parent.cellWidth : parent.width)
                : 0
              visible: panel.gpu !== null && panel.gpu.temp !== null

              Meter {
                  panel: panel
                label: strings.t("panel.temperature")
                value: panel.gpu && panel.gpu.temp !== null ? panel.celsius(panel.gpu.temp) : ""
                fraction: fill(panel.gpu ? panel.gpu.temp : null, 100)
                fillColor: heatColor(panel.gpu ? panel.gpu.temp : null, 80, 90)
              }
            }

            CardBox {
                panel: panel
              width: visible
                ? (panel.gpu !== null && panel.gpu.temp !== null ? parent.cellWidth : parent.width)
                : 0
              visible: panel.gpu !== null && panel.gpu.vramTotal !== null

              Meter {
                  panel: panel
                label: strings.t("panel.vram")
                value: vramText()
                fraction: panel.gpu && panel.gpu.vramUsed !== null && panel.gpu.vramTotal
                  ? fill(panel.gpu.vramUsed, panel.gpu.vramTotal) : 0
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
              visible: panel.gpu === null || panel.gpu.name === ""
              text: strings.t("panel.noGpu")
              color: Commons.Util.alpha(panel.foreground, 0.6)
              font.family: panel.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
              width: parent.width
            }

            Text {
              textFormat: Text.PlainText
              visible: panel.gpu !== null && panel.gpu.name !== ""
              text: panel.gpu ? panel.gpu.name : ""
              color: Commons.Util.alpha(panel.foreground, 0.75)
              font.family: panel.fontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
              width: parent.width
            }

            StatRow {
                panel: panel
              visible: panel.gpu !== null && panel.gpu.power !== null
              label: strings.t("panel.power")
              value: panel.gpu && panel.gpu.power !== null ? watts(panel.gpu.power) : ""
            }

            StatRow {
                panel: panel
              visible: panel.gpu !== null
                && (panel.gpu.powerDefLimit !== null || panel.gpu.powerMaxLimit !== null)
              label: strings.t("panel.powerLimits")
              value: panel.gpu
                ? strings.t("values.powerLimits")
                    .arg(panel.gpu.powerDefLimit !== null ? numbered(panel.gpu.powerDefLimit, 0) : "\u2014")
                    .arg(panel.gpu.powerMaxLimit !== null ? numbered(panel.gpu.powerMaxLimit, 0) : "\u2014")
                : ""
            }
          }
        }
