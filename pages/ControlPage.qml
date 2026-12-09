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

        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: pageRoot.pp.tab === 9 && pageRoot.pp.ec && pageRoot.pp.ec.oc !== null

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
              value: !!pageRoot.pp.ec && pageRoot.pp.ec.oc !== null && pageRoot.pp.ec.oc.core > 0
              onToggled: {
                var turningOn = !(pageRoot.pp.ec && pageRoot.pp.ec.oc && pageRoot.pp.ec.oc.core > 0)
                ecOverride.oc = { core: turningOn ? 100 : 0, mem: turningOn ? 400 : 0 }
                pageRoot.pp.sendEcCommand(turningOn ? "oc-on" : "oc-off")
              }
            }
          }
        }

        // ---------- Display ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: pageRoot.pp.tab === 9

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

