import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../components"
import "../../PanelStub.js" as PanelStub
import "ControlLogic.js" as ControlLogic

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

  ControlProbe {
    id: probe
    intervalSec: pageRoot.pp.pollSeconds > 0 ? pageRoot.pp.pollSeconds : 3
    active: pageRoot.visible && pageRoot.pp.opened === true
  }

  // 显卡模式: 读厂商的 SaSetup 字节 (0xB1/0xB7)。Linux 运行时不能写这个
  // 变量, 所以切换交给 root 助手排一次 UEFI Shell 启动; 重启才生效。
  property string muxMode: ""
  property string muxModeText: ""
  property string muxPending: ""
  readonly property string muxPendingText: muxPending === "mux-direct"
    ? strings.t("display.muxDirect") : strings.t("display.muxHybrid")
  Process {
    id: muxProbe
    command: ["od", "-An", "-v", "-tu1",
      "/sys/firmware/efi/efivars/SaSetup-72c5e28c-7783-43a1-8767-fad73fccafa4"]
    stdout: StdioCollector {
      onStreamFinished: {
        var f = this.text.trim().split(/[\s]+/)
        var mode = ""
        if (f.length > 187) {
          if (f[181] === "1" && f[187] === "0") mode = "direct"
          else if (f[181] === "4" && f[187] === "2") mode = "hybrid"
        }
        pageRoot.muxMode = mode
        pageRoot.muxModeText = mode === "direct" ? strings.t("display.muxDirect")
          : mode === "hybrid" ? strings.t("display.muxHybrid") : strings.t("display.muxUnknown")
      }
    }
  }
  Timer {
    interval: (pageRoot.pp.pollSeconds > 0 ? pageRoot.pp.pollSeconds : 3) * 1000
    running: pageRoot.visible && pageRoot.pp.opened === true
    repeat: true
    triggeredOnStart: true
    onTriggered: muxProbe.running = true
  }

  width: parent.width
  spacing: Style.space(8)
  visible: pageRoot.pp.tab === 10

        // ---------- Control center: thermal modes and fan full speed ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: pageRoot.pp.tab === 10 && pageRoot.pp.ecWritable

          PanelSectionHeader {
            text: strings.t("cc.title")
            foreground: pageRoot.pp.foreground
            fontFamily: pageRoot.pp.fontFamily
          }

          GroupBox {
              panel: panel
            width: parent.width

            Row {
              id: modeRow
              width: parent.width
              spacing: Style.space(6)

              readonly property real cellWidth: (width - spacing * 2) / 3

              Repeater {
                model: [1, 2, 3]
                Button {
                  required property var modelData
                  width: modeRow.cellWidth
                  height: Style.spacing.controlHeight
                  text: modelData === 1 ? strings.t("cc.office")
                    : modelData === 2 ? strings.t("cc.gaming") : strings.t("cc.turbo")
                  fontSize: Style.font.bodySmall
                  foreground: pageRoot.pp.foreground
                  fontFamily: pageRoot.pp.fontFamily
                  bordered: true
                  active: pageRoot.pp.ec && pageRoot.pp.ec.mode === modelData
                  enabled: modelData !== 3 || (pageRoot.pp.ec && pageRoot.pp.ec.power === 3)
                  opacity: enabled ? 1 : 0.4
                  tooltipText: modelData === 3 ? strings.t("cc.turboNeedsAc") : ""
                  onClicked: pageRoot.pp.setThermalMode(modelData)
                }
              }
            }

            Text {
              width: parent.width
              visible: pageRoot.pp.ec && pageRoot.pp.ec.power !== 3
              text: strings.t("cc.turboNeedsAc")
              color: Commons.Util.alpha(pageRoot.pp.foreground, 0.55)
              font.family: pageRoot.pp.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            ToggleRow {
                panel: panel
              label: strings.t("cc.fanfull")
              value: !!pageRoot.pp.ec && pageRoot.pp.ec.fanfull
              onToggled: pageRoot.pp.toggleFanFull()
            }
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: pageRoot.pp.tab === 10 && ControlLogic.gpuOverclockVisible(pageRoot.stats)

          PanelSectionHeader {
            text: strings.t("panel.gpu")
            foreground: pageRoot.pp.foreground
            fontFamily: pageRoot.pp.fontFamily
          }

          GroupBox {
              panel: panel
            width: parent.width

            ToggleRow {
                panel: panel
              id: ocToggle
              label: strings.t("cc.oc")
              helpText: strings.t("cc.ocHint")
              value: pageRoot.pp.ec && pageRoot.pp.ec.oc ? pageRoot.pp.ec.oc.core > 0 : false
              onToggled: {
                var turningOn = !(pageRoot.pp.ec && pageRoot.pp.ec.oc && pageRoot.pp.ec.oc.core > 0)
                pageRoot.pp.ecOverride.oc = { core: turningOn ? 100 : 0, mem: turningOn ? 400 : 0 }
                pageRoot.pp.sendEcCommand(turningOn ? "oc-on" : "oc-off")
              }
            }
          }
        }

        // ---------- Display ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: pageRoot.pp.tab === 10

          PanelSectionHeader {
            text: strings.t("display.title")
            foreground: pageRoot.pp.foreground
            fontFamily: pageRoot.pp.fontFamily
          }

          GroupBox {
              panel: panel
            width: parent.width

            Row {
              id: displayRow
              width: parent.width
              spacing: Style.space(6)

              readonly property real cellWidth: (width - spacing * 2) / 3

              Repeater {
                model: [0, 1, 2]
                Button {
                  required property var modelData
                  width: displayRow.cellWidth
                  height: Style.spacing.controlHeight
                  text: modelData === 0 ? strings.t("display.standard")
                    : modelData === 1 ? strings.t("display.eye") : strings.t("display.night")
                  fontSize: Style.font.bodySmall
                  foreground: pageRoot.pp.foreground
                  fontFamily: pageRoot.pp.fontFamily
                  bordered: true
                  active: pageRoot.pp.displayMode === modelData
                  onClicked: pageRoot.pp.setDisplayMode(modelData === 0 ? "standard" : (modelData === 1 ? "eye" : "night"))
                }
              }
            }

            Text {
              width: parent.width
              text: strings.t("display.muxCurrent").arg(pageRoot.muxModeText)
              color: Commons.Util.alpha(pageRoot.pp.foreground, 0.75)
              font.family: pageRoot.pp.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            Button {
              width: parent.width
              height: Style.spacing.controlHeight
              text: pageRoot.muxPending !== "" ? strings.t("display.muxCancel")
                : pageRoot.muxMode === "direct" ? strings.t("display.muxToHybrid")
                : pageRoot.muxMode === "hybrid" ? strings.t("display.muxToDirect")
                : strings.t("display.muxUnknown")
              fontSize: Style.font.bodySmall
              foreground: pageRoot.pp.foreground
              fontFamily: pageRoot.pp.fontFamily
              bordered: true
              enabled: pageRoot.pp.ecWritable && pageRoot.muxMode !== ""
              tooltipText: pageRoot.pp.ecWritable ? "" : strings.t("panel.noFanEc")
              onClicked: {
                if (pageRoot.muxPending !== "") {
                  pageRoot.pp.sendEcCommand("mux-cancel")
                  pageRoot.muxPending = ""
                  return
                }
                var next = pageRoot.muxMode === "direct" ? "mux-hybrid" : "mux-direct"
                pageRoot.muxPending = next
                pageRoot.pp.sendEcCommand(next)
              }
            }

            Text {
              width: parent.width
              visible: pageRoot.muxPending !== ""
              text: strings.t("display.muxPendingLine").arg(pageRoot.muxPendingText)
              color: pageRoot.pp.urgent
              font.family: pageRoot.pp.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            Button {
              width: parent.width
              height: Style.spacing.controlHeight
              text: strings.t("display.screenOff")
              fontSize: Style.font.bodySmall
              foreground: pageRoot.pp.foreground
              fontFamily: pageRoot.pp.fontFamily
              bordered: true
              onClicked: pageRoot.pp.screenOff()
            }
          }
        }
}
