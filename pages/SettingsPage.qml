import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../components"

        Column {
  property var panel
  property var keyCatcher
  id: settingsColumn
          width: parent.width
          spacing: Style.space(8)
          visible: panel.tab === 10

          PanelSeparator { foreground: panel.foreground }

          PanelSectionHeader {
            text: strings.t("tab.settings")
            foreground: panel.foreground
            fontFamily: panel.fontFamily
          }

          GroupBox {
              panel: panel
            width: parent.width

            Text {
              textFormat: Text.PlainText
              text: strings.t("settings.refresh")
              color: Commons.Util.alpha(panel.foreground, 0.6)
              font.family: panel.fontFamily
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
                  foreground: panel.foreground
                  fontFamily: panel.fontFamily
                  bordered: true
                  active: panel.pollSeconds === modelData
                  onClicked: panel.saveSetting("refreshIntervalSec", modelData)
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
              color: Commons.Util.alpha(panel.foreground, 0.6)
              font.family: panel.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            ToggleRow {
                panel: panel
              glyph: "\uf2db"
              label: strings.t("settings.cpu")
              value: panel.barCpu
              onToggled: panel.saveSetting("barShowCpu", !panel.barCpu)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf108"
              label: strings.t("settings.gpu")
              value: panel.barGpu
              onToggled: panel.saveSetting("barShowGpu", !panel.barGpu)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf2c9"
              label: strings.t("settings.cpuTemp")
              value: panel.barCpuTemp
              onToggled: panel.saveSetting("barShowCpuTemp", !panel.barCpuTemp)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf2c7"
              label: strings.t("settings.gpuTemp")
              value: panel.barGpuTemp
              onToggled: panel.saveSetting("barShowGpuTemp", !panel.barGpuTemp)
            }

            ToggleRow {
                panel: panel
              glyph: "\uDB80\uDE10"
              label: strings.t("settings.fan")
              value: panel.barFan
              onToggled: panel.saveSetting("barShowFan", !panel.barFan)
            }

            ToggleRow {
                panel: panel
              glyph: "\uDB80\uDF5B"
              label: strings.t("settings.memory")
              value: panel.barMemory
              onToggled: panel.saveSetting("barShowMemory", !panel.barMemory)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf0ac"
              label: strings.t("settings.network")
              value: panel.barNetwork
              onToggled: panel.saveSetting("barShowNetwork", !panel.barNetwork)
            }
          }

          GroupBox {
              panel: panel
            width: parent.width

            Text {
              textFormat: Text.PlainText
              text: strings.t("settings.fanHelper")
              color: Commons.Util.alpha(panel.foreground, 0.6)
              font.family: panel.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Row {
              width: parent.width
              spacing: Style.space(6)

              Button {
                width: parent.width
                height: Style.spacing.controlHeight
                visible: panel.fan === null && panel.ecFan
                text: strings.t("fan.install")
                fontSize: Style.font.bodySmall
                foreground: panel.foreground
                fontFamily: panel.fontFamily
                bordered: true
                onClicked: panel.manageFanReader(false)
              }

              Button {
                width: parent.width
                height: Style.spacing.controlHeight
                visible: panel.ecReader
                text: strings.t("fan.uninstall")
                fontSize: Style.font.bodySmall
                foreground: panel.foreground
                fontFamily: panel.fontFamily
                bordered: true
                onClicked: panel.manageFanReader(true)
              }
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("settings.hint")
            color: Commons.Util.alpha(panel.foreground, 0.55)
            font.family: panel.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }
