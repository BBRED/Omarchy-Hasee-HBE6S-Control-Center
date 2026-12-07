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
          visible: panel.tab === 7 && panel.ec !== null

          PanelSeparator { foreground: panel.foreground }

          PanelSectionHeader {
            text: strings.t("light.title")
            foreground: panel.foreground
            fontFamily: panel.fontFamily
          }

          GroupBox {
              panel: panel
            width: parent.width

            Row {
              id: zoneRow
              width: parent.width
              spacing: Style.space(6)
              visible: panel.lightZones.length > 0

              Repeater {
                model: panel.lightZones
                Button {
                  required property var modelData
                  height: Style.spacing.controlHeight
                  text: modelData.zone === 0 ? strings.t("light.zone0")
                    : modelData.zone === 1 ? strings.t("light.zone1") : strings.t("light.zone2")
                  fontSize: Style.font.caption
                  foreground: panel.foreground
                  fontFamily: panel.fontFamily
                  width: (zoneRow.width - zoneRow.spacing * 2) / 3
                  active: panel.lightZone === modelData.zone
                  onClicked: panel.lightZone = modelData.zone
                }
              }
            }

            Row {
              id: effectRow
              width: parent.width
              spacing: Style.space(3)
              visible: panel.lightZones.length > 0

              readonly property real cellWidth: (width - spacing * 7) / 8

              Repeater {
                model: [0, 1, 2, 3, 4, 5, 6, 7]
                Button {
                  required property var modelData
                  width: effectRow.cellWidth
                  height: Style.spacing.controlHeight
                  text: panel.effectLabel(modelData)
                  fontSize: Style.font.caption
                  foreground: panel.foreground
                  fontFamily: panel.fontFamily
                  bordered: true
                  active: panel.lightCurrent !== null && panel.lightCurrent.effect === modelData
                  onClicked: panel.setLight(modelData,
                    panel.lightCurrent ? panel.lightCurrent.brightness : 128,
                    panel.lightCurrent ? panel.lightCurrent.r : 255,
                    panel.lightCurrent ? panel.lightCurrent.g : 186,
                    panel.lightCurrent ? panel.lightCurrent.b : 0)
                }
              }
            }

            Row {
              id: brightnessRow
              width: parent.width
              spacing: Style.space(6)
              visible: panel.lightZones.length > 0

              readonly property real cellWidth: (width - spacing * 2) / 3

              Repeater {
                model: [64, 128, 255]
                Button {
                  required property var modelData
                  width: brightnessRow.cellWidth
                  height: Style.spacing.controlHeight
                  text: modelData === 64 ? strings.t("light.dim")
                    : modelData === 128 ? strings.t("light.mid") : strings.t("light.bright")
                  fontSize: Style.font.caption
                  foreground: panel.foreground
                  fontFamily: panel.fontFamily
                  bordered: true
                  active: panel.lightCurrent !== null && panel.lightCurrent.brightness === modelData
                  onClicked: panel.setLight(panel.lightCurrent ? panel.lightCurrent.effect : 0, modelData,
                    panel.lightCurrent ? panel.lightCurrent.r : 255,
                    panel.lightCurrent ? panel.lightCurrent.g : 186,
                    panel.lightCurrent ? panel.lightCurrent.b : 0)
                }
              }
            }

            Row {
              id: colourRow
              width: parent.width
              spacing: Style.space(4)
              visible: panel.lightZones.length > 0

              readonly property real cellWidth: (width - spacing * 5) / 6

              Repeater {
                model: [
                  { r: 255, g: 255, b: 255 },
                  { r: 255, g: 45, b: 45 },
                  { r: 34, g: 197, b: 94 },
                  { r: 59, g: 130, b: 246 },
                  { r: 255, g: 186, b: 0 },
                  { r: 168, g: 85, b: 247 }
                ]
                Rectangle {
                  id: colourButton
                  required property var modelData
                  // A plain colour tile instead of the kit Button: the kit
                  // paints a grey hover fill that washes the swatch out, and
                  // the old black selection ring fought the colour. Selection
                  // is now a 3 px ring in the theme foreground, and hover
                  // only thins the outline, so the colour never changes.
                  readonly property bool chosen: panel.lightCurrent !== null
                    && panel.lightCurrent.r === modelData.r
                    && panel.lightCurrent.g === modelData.g
                    && panel.lightCurrent.b === modelData.b
                  width: colourRow.cellWidth
                  height: Style.spacing.controlHeight
                  radius: Style.cornerRadius
                  color: Qt.rgba(modelData.r / 255, modelData.g / 255,
                                 modelData.b / 255, 1)
                  border.width: chosen ? 3 : (hover.containsMouse ? 2 : 0)
                  border.color: panel.foreground
                  Behavior on border.width {
                    NumberAnimation { duration: Style.duration(120) }
                  }

                  MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.setLight(
                      panel.lightCurrent ? panel.lightCurrent.effect : 0,
                      panel.lightCurrent ? panel.lightCurrent.brightness : 128,
                      colourButton.modelData.r, colourButton.modelData.g,
                      colourButton.modelData.b)
                  }
                }
              }
            }

            Button {
              width: parent.width
              height: Style.spacing.controlHeight
              text: panel.lightCurrent && panel.lightCurrent.brightness > 0
                ? strings.t("light.off") : strings.t("light.on")
              fontSize: Style.font.caption
              foreground: panel.foreground
              fontFamily: panel.fontFamily
              bordered: true
              onClicked: panel.toggleLight()
            }

            ToggleRow {
                panel: panel
              label: strings.t("light.kbdled")
              value: panel.kbdledState === 1
              helpText: strings.t("light.kbdledHint")
              onToggled: {
                var turningOn = panel.kbdledState !== 1
                panel.kbdledOverride = turningOn ? 1 : 0
                panel.sendEcCommand(turningOn ? "kbdled-on" : "kbdled-off")
              }
            }

            ToggleRow {
                panel: panel
              glyph: "\uf17a"   // the Windows key
              label: "键"
              onText: strings.t("light.winlockOn")
              offText: strings.t("light.winlockOff")
              value: panel.winlockState === 1
              onToggled: {
                var turningOn = panel.winlockState !== 1
                panel.winlockOverride = turningOn ? 1 : 0
                panel.sendEcCommand(turningOn ? "winlock-on" : "winlock-off")
              }
            }

            // A controller that stopped answering is reported, never hidden: the
            // bridge latches on the first error and stops writing for good.
            Text {
              width: parent.width
              visible: !!(panel.lighting && panel.lighting.blocked)
              textFormat: Text.PlainText
              text: panel.lighting && panel.lighting.blocked
                ? strings.t("light.blocked").arg(panel.lighting.blocked) : ""
              color: panel.urgent
              font.family: panel.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }

        
          }
        }
