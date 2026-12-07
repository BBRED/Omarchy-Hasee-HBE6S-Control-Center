import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../components"

Item {
  id: pageRoot
  property var panel
  property var keyCatcher
  width: parent.width

        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: panel.tab === 9 && panel.ec && panel.ec.oc !== null

          PanelSectionHeader {
            text: strings.t("panel.gpu")
            foreground: panel.foreground
            fontFamily: panel.fontFamily
          }

          GroupBox {
              panel: panel
            width: parent.width

            ToggleRow {
                panel: panel
              id: ocToggle
              label: strings.t("cc.oc")
              helpText: strings.t("cc.ocHint")
              value: !!panel.ec && panel.ec.oc !== null && panel.ec.oc.core > 0
              onToggled: {
                var turningOn = !(panel.ec && panel.ec.oc && panel.ec.oc.core > 0)
                ecOverride.oc = { core: turningOn ? 100 : 0, mem: turningOn ? 400 : 0 }
                panel.sendEcCommand(turningOn ? "oc-on" : "oc-off")
              }
            }
          }
        }

        // ---------- Display ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: panel.tab === 9

          PanelSectionHeader {
            text: strings.t("display.title")
            foreground: panel.foreground
            fontFamily: panel.fontFamily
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
                  foreground: panel.foreground
                  fontFamily: panel.fontFamily
                  bordered: true
                  active: panel.displayMode === modelData
                  onClicked: panel.setDisplayMode(modelData === 0 ? "standard" : (modelData === 1 ? "eye" : "night"))
                }
              }
            }

            Button {
              width: parent.width
              height: Style.spacing.controlHeight
              text: strings.t("display.screenOff")
              fontSize: Style.font.bodySmall
              foreground: panel.foreground
              fontFamily: panel.fontFamily
              bordered: true
              onClicked: panel.screenOff()
            }
          }
        }
}

