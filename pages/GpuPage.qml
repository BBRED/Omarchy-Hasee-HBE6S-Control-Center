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
          visible: pageRoot.pp.tab === 2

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
              visible: pageRoot.pp.gpu !== null && pageRoot.pp.gpu.usage !== null

              Meter {
                  panel: panel
                label: strings.t("panel.usage")
                value: pageRoot.pp.gpu && pageRoot.pp.gpu.usage !== null ? pageRoot.pp.percent(pageRoot.pp.gpu.usage) : ""
                fraction: fill(pageRoot.pp.gpu ? pageRoot.pp.gpu.usage : null, 100)
              }
            }

            CardBox {
                panel: panel
              width: visible
                ? (pageRoot.pp.gpu !== null && pageRoot.pp.gpu.usage !== null ? parent.cellWidth : parent.width)
                : 0
              visible: pageRoot.pp.gpu !== null && pageRoot.pp.gpu.freqCur !== null

              Meter {
                  panel: panel
                label: strings.t("panel.frequency")
                value: pageRoot.pp.gpu && pageRoot.pp.gpu.freqCur !== null
                  ? numbered(pageRoot.pp.gpu.freqCur, 0)
                    + (pageRoot.pp.gpu.freqMax !== null ? " / " + numbered(pageRoot.pp.gpu.freqMax, 0) : "") + " MHz"
                  : ""
                fraction: fill(pageRoot.pp.gpu ? pageRoot.pp.gpu.freqCur : null, pageRoot.pp.gpu && pageRoot.pp.gpu.freqMax !== null ? pageRoot.pp.gpu.freqMax : 1)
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
                ? (pageRoot.pp.gpu !== null && pageRoot.pp.gpu.temp !== null ? parent.cellWidth : parent.width)
                : 0
              visible: pageRoot.pp.gpu !== null && pageRoot.pp.gpu.temp !== null

              Meter {
                  panel: panel
                label: strings.t("panel.temperature")
                value: pageRoot.pp.gpu && pageRoot.pp.gpu.temp !== null ? pageRoot.pp.celsius(pageRoot.pp.gpu.temp) : ""
                fraction: fill(pageRoot.pp.gpu ? pageRoot.pp.gpu.temp : null, 100)
                fillColor: heatColor(pageRoot.pp.gpu ? pageRoot.pp.gpu.temp : null, 80, 90)
              }
            }

            CardBox {
                panel: panel
              width: visible
                ? (pageRoot.pp.gpu !== null && pageRoot.pp.gpu.temp !== null ? parent.cellWidth : parent.width)
                : 0
              visible: pageRoot.pp.gpu !== null && pageRoot.pp.gpu.vramTotal !== null

              Meter {
                  panel: panel
                label: strings.t("panel.vram")
                value: vramText()
                fraction: pageRoot.pp.gpu && pageRoot.pp.gpu.vramUsed !== null && pageRoot.pp.gpu.vramTotal
                  ? fill(pageRoot.pp.gpu.vramUsed, pageRoot.pp.gpu.vramTotal) : 0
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
              visible: pageRoot.pp.gpu === null || pageRoot.pp.gpu.name === ""
              text: strings.t("panel.noGpu")
              color: Commons.Util.alpha(pageRoot.pp.foreground, 0.6)
              font.family: pageRoot.pp.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
              width: parent.width
            }

            Text {
              textFormat: Text.PlainText
              visible: pageRoot.pp.gpu !== null && pageRoot.pp.gpu.name !== ""
              text: pageRoot.pp.gpu ? pageRoot.pp.gpu.name : ""
              color: Commons.Util.alpha(pageRoot.pp.foreground, 0.75)
              font.family: pageRoot.pp.fontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
              width: parent.width
            }

            StatRow {
                panel: panel
              visible: pageRoot.pp.gpu !== null && pageRoot.pp.gpu.power !== null
              label: strings.t("panel.power")
              value: pageRoot.pp.gpu && pageRoot.pp.gpu.power !== null ? watts(pageRoot.pp.gpu.power) : ""
            }

            StatRow {
                panel: panel
              visible: pageRoot.pp.gpu !== null
                && (pageRoot.pp.gpu.powerDefLimit !== null || pageRoot.pp.gpu.powerMaxLimit !== null)
              label: strings.t("panel.powerLimits")
              value: pageRoot.pp.gpu
                ? strings.t("values.powerLimits")
                    .arg(pageRoot.pp.gpu.powerDefLimit !== null ? numbered(pageRoot.pp.gpu.powerDefLimit, 0) : "\u2014")
                    .arg(pageRoot.pp.gpu.powerMaxLimit !== null ? numbered(pageRoot.pp.gpu.powerMaxLimit, 0) : "\u2014")
                : ""
            }
          }
        }
