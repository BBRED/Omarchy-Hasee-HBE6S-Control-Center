import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../components"
import "../../PanelStub.js" as PanelStub
import "SettingsLogic.js" as SettingsLogic

        Column {
  id: pageRoot
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
  property var keyCatcher
  // Exposed to PanelContent: immediate refresh and read-failure state.
  property var probeRef: probe

  // Page-owned collector: this page's slice of the machine, sampled only
  // while the page is visible and the panel is open.
  property var stats: probe.stats

  SettingsProbe {
    id: probe
    intervalSec: pageRoot.pp.pollSeconds > 0 ? pageRoot.pp.pollSeconds : 3
    active: pageRoot.visible && pageRoot.pp.opened === true
  }

          width: parent.width
          spacing: Style.space(8)
          visible: pageRoot.pp.tab === 10

          PanelSeparator { foreground: pageRoot.pp.foreground }

          PanelSectionHeader {
            text: strings.t("tab.settings")
            foreground: pageRoot.pp.foreground
            fontFamily: pageRoot.pp.fontFamily
          }

          GroupBox {
              panel: panel
            width: parent.width

            Text {
              textFormat: Text.PlainText
              text: strings.t("settings.refresh")
              color: Commons.Util.alpha(pageRoot.pp.foreground, 0.6)
              font.family: pageRoot.pp.fontFamily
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
                  foreground: pageRoot.pp.foreground
                  fontFamily: pageRoot.pp.fontFamily
                  bordered: true
                  active: pageRoot.pp.pollSeconds === modelData
                  onClicked: pageRoot.pp.saveSetting("refreshIntervalSec", modelData)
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
              color: Commons.Util.alpha(pageRoot.pp.foreground, 0.6)
              font.family: pageRoot.pp.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            ToggleRow {
                panel: panel
              glyph: "\uf2db"
              label: strings.t("settings.cpu")
              value: pageRoot.pp.barCpu
              onToggled: pageRoot.pp.saveSetting("barShowCpu", !pageRoot.pp.barCpu)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf108"
              label: strings.t("settings.gpu")
              value: pageRoot.pp.barGpu
              onToggled: pageRoot.pp.saveSetting("barShowGpu", !pageRoot.pp.barGpu)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf2c9"
              label: strings.t("settings.cpuTemp")
              value: pageRoot.pp.barCpuTemp
              onToggled: pageRoot.pp.saveSetting("barShowCpuTemp", !pageRoot.pp.barCpuTemp)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf2c7"
              label: strings.t("settings.gpuTemp")
              value: pageRoot.pp.barGpuTemp
              onToggled: pageRoot.pp.saveSetting("barShowGpuTemp", !pageRoot.pp.barGpuTemp)
            }

            ToggleRow {
                panel: panel
              glyph: "\uDB80\uDE10"
              label: strings.t("settings.fan")
              value: pageRoot.pp.barFan
              onToggled: pageRoot.pp.saveSetting("barShowFan", !pageRoot.pp.barFan)
            }

            ToggleRow {
                panel: panel
              glyph: "\uDB80\uDF5B"
              label: strings.t("settings.memory")
              value: pageRoot.pp.barMemory
              onToggled: pageRoot.pp.saveSetting("barShowMemory", !pageRoot.pp.barMemory)
            }

            ToggleRow {
                panel: panel
              glyph: "\uf0ac"
              label: strings.t("settings.network")
              value: pageRoot.pp.barNetwork
              onToggled: pageRoot.pp.saveSetting("barShowNetwork", !pageRoot.pp.barNetwork)
            }
          }

          GroupBox {
              panel: panel
            width: parent.width

            Text {
              textFormat: Text.PlainText
              text: strings.t("settings.fanHelper")
              color: Commons.Util.alpha(pageRoot.pp.foreground, 0.6)
              font.family: pageRoot.pp.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Row {
              width: parent.width
              spacing: Style.space(6)

              Button {
                width: parent.width
                height: Style.spacing.controlHeight
                visible: SettingsLogic.fanInstallVisible(pageRoot.stats)
                text: strings.t("fan.install")
                fontSize: Style.font.bodySmall
                foreground: pageRoot.pp.foreground
                fontFamily: pageRoot.pp.fontFamily
                bordered: true
                onClicked: pageRoot.pp.manageFanReader(false)
              }

              Button {
                width: parent.width
                height: Style.spacing.controlHeight
                visible: SettingsLogic.fanUninstallVisible(pageRoot.stats)
                text: strings.t("fan.uninstall")
                fontSize: Style.font.bodySmall
                foreground: pageRoot.pp.foreground
                fontFamily: pageRoot.pp.fontFamily
                bordered: true
                onClicked: pageRoot.pp.manageFanReader(true)
              }
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("settings.hint")
            color: Commons.Util.alpha(pageRoot.pp.foreground, 0.55)
            font.family: pageRoot.pp.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }
