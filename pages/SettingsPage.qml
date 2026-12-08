import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../components"
import "../PanelStub.js" as PanelStub

        Column {
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
  property var keyCatcher
  id: settingsColumn
          width: parent.width
          spacing: Style.space(8)
          visible: pp.tab === 10

          PanelSeparator { foreground: pp.foreground }

          PanelSectionHeader {
            text: strings.t("tab.settings")
            foreground: pp.foreground
            fontFamily: pp.fontFamily
          }

          GroupBox {
              panel: panel
            width: parent.width

            Text {
              textFormat: Text.PlainText
              text: strings.t("settings.refresh")
              color: Commons.Util.alpha(pp.foreground, 0.6)
              font.family: pp.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Row {
              id: refreshRow
            width: parent.width
            spacing: Style.space(4)

              readonly property real cellWidth: (width - spacing * 4) / 5

              Repeater {
                model: [1, 2, 3, 5, 10]

                Button {
                  required property var modelData
                  width: refreshRow.cellWidth
                  height: Style.spacing.controlHeight
                  text: strings.t("settings.seconds").arg(modelData)
                  fontSize: Style.font.caption
                  foreground: pp.foreground
                  fontFamily: pp.fontFamily
                  bordered: true
                  active: pp.pollSeconds === modelData
                  onClicked: pp.saveSetting("refreshIntervalSec", modelData)
                }
              }
            }
          }

          GroupBox {
              panel: panel
            width: parent.width

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: strings.t("settings.bar")
              color: Commons.Util.alpha(pp.foreground, 0.6)
              font.family: pp.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            ToggleRow {
                panel: panel
              glyph: "\uf2db"
              label: strings.t("settings.cpu")
              value: pp.barCpu
              onToggled: pp.saveSetting("barShowCpu", !pp.barCpu)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf108"
              label: strings.t("settings.gpu")
              value: pp.barGpu
              onToggled: pp.saveSetting("barShowGpu", !pp.barGpu)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf2c9"
              label: strings.t("settings.cpuTemp")
              value: pp.barCpuTemp
              onToggled: pp.saveSetting("barShowCpuTemp", !pp.barCpuTemp)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf2c7"
              label: strings.t("settings.gpuTemp")
              value: pp.barGpuTemp
              onToggled: pp.saveSetting("barShowGpuTemp", !pp.barGpuTemp)
            }

            ToggleRow {
                panel: panel
              glyph: "\uDB80\uDE10"
              label: strings.t("settings.fan")
              value: pp.barFan
              onToggled: pp.saveSetting("barShowFan", !pp.barFan)
            }

            ToggleRow {
                panel: panel
              glyph: "\uDB80\uDF5B"
              label: strings.t("settings.memory")
              value: pp.barMemory
              onToggled: pp.saveSetting("barShowMemory", !pp.barMemory)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf0ac"
              label: strings.t("settings.network")
              value: pp.barNetwork
              onToggled: pp.saveSetting("barShowNetwork", !pp.barNetwork)
            }
          }

          GroupBox {
              panel: panel
            width: parent.width

            Text {
              textFormat: Text.PlainText
              text: strings.t("settings.fanHelper")
              color: Commons.Util.alpha(pp.foreground, 0.6)
              font.family: pp.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Row {
              width: parent.width
              spacing: Style.space(6)

              Button {
                width: parent.width
                height: Style.spacing.controlHeight
                visible: pp.fan === null && pp.ecFan
                text: strings.t("fan.install")
                fontSize: Style.font.bodySmall
                foreground: pp.foreground
                fontFamily: pp.fontFamily
                bordered: true
                onClicked: pp.manageFanReader(false)
              }

              Button {
                width: parent.width
                height: Style.spacing.controlHeight
                visible: pp.ecReader
                text: strings.t("fan.uninstall")
                fontSize: Style.font.bodySmall
                foreground: pp.foreground
                fontFamily: pp.fontFamily
                bordered: true
                onClicked: pp.manageFanReader(true)
              }
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("settings.hint")
            color: Commons.Util.alpha(pp.foreground, 0.55)
            font.family: pp.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }
