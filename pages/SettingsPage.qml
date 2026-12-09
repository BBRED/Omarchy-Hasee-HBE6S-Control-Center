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
          visible: settingsColumn.pp.tab === 10

          PanelSeparator { foreground: settingsColumn.pp.foreground }

          PanelSectionHeader {
            text: strings.t("tab.settings")
            foreground: settingsColumn.pp.foreground
            fontFamily: settingsColumn.pp.fontFamily
          }

          GroupBox {
              panel: panel
            width: parent.width

            Text {
              textFormat: Text.PlainText
              text: strings.t("settings.refresh")
              color: Commons.Util.alpha(settingsColumn.pp.foreground, 0.6)
              font.family: settingsColumn.pp.fontFamily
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
                  foreground: settingsColumn.pp.foreground
                  fontFamily: settingsColumn.pp.fontFamily
                  bordered: true
                  active: settingsColumn.pp.pollSeconds === modelData
                  onClicked: settingsColumn.pp.saveSetting("refreshIntervalSec", modelData)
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
              color: Commons.Util.alpha(settingsColumn.pp.foreground, 0.6)
              font.family: settingsColumn.pp.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            ToggleRow {
                panel: panel
              glyph: "\uf2db"
              label: strings.t("settings.cpu")
              value: settingsColumn.pp.barCpu
              onToggled: settingsColumn.pp.saveSetting("barShowCpu", !settingsColumn.pp.barCpu)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf108"
              label: strings.t("settings.gpu")
              value: settingsColumn.pp.barGpu
              onToggled: settingsColumn.pp.saveSetting("barShowGpu", !settingsColumn.pp.barGpu)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf2c9"
              label: strings.t("settings.cpuTemp")
              value: settingsColumn.pp.barCpuTemp
              onToggled: settingsColumn.pp.saveSetting("barShowCpuTemp", !settingsColumn.pp.barCpuTemp)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf2c7"
              label: strings.t("settings.gpuTemp")
              value: settingsColumn.pp.barGpuTemp
              onToggled: settingsColumn.pp.saveSetting("barShowGpuTemp", !settingsColumn.pp.barGpuTemp)
            }

            ToggleRow {
                panel: panel
              glyph: "\uDB80\uDE10"
              label: strings.t("settings.fan")
              value: settingsColumn.pp.barFan
              onToggled: settingsColumn.pp.saveSetting("barShowFan", !settingsColumn.pp.barFan)
            }

            ToggleRow {
                panel: panel
              glyph: "\uDB80\uDF5B"
              label: strings.t("settings.memory")
              value: settingsColumn.pp.barMemory
              onToggled: settingsColumn.pp.saveSetting("barShowMemory", !settingsColumn.pp.barMemory)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf0ac"
              label: strings.t("settings.network")
              value: settingsColumn.pp.barNetwork
              onToggled: settingsColumn.pp.saveSetting("barShowNetwork", !settingsColumn.pp.barNetwork)
            }
          }

          GroupBox {
              panel: panel
            width: parent.width

            Text {
              textFormat: Text.PlainText
              text: strings.t("settings.fanHelper")
              color: Commons.Util.alpha(settingsColumn.pp.foreground, 0.6)
              font.family: settingsColumn.pp.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Row {
              width: parent.width
              spacing: Style.space(6)

              Button {
                width: parent.width
                height: Style.spacing.controlHeight
                visible: settingsColumn.pp.fan === null && settingsColumn.pp.ecFan
                text: strings.t("fan.install")
                fontSize: Style.font.bodySmall
                foreground: settingsColumn.pp.foreground
                fontFamily: settingsColumn.pp.fontFamily
                bordered: true
                onClicked: settingsColumn.pp.manageFanReader(false)
              }

              Button {
                width: parent.width
                height: Style.spacing.controlHeight
                visible: settingsColumn.pp.ecReader
                text: strings.t("fan.uninstall")
                fontSize: Style.font.bodySmall
                foreground: settingsColumn.pp.foreground
                fontFamily: settingsColumn.pp.fontFamily
                bordered: true
                onClicked: settingsColumn.pp.manageFanReader(true)
              }
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("settings.hint")
            color: Commons.Util.alpha(settingsColumn.pp.foreground, 0.55)
            font.family: settingsColumn.pp.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }
