import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../components"
import "../../PanelStub.js" as PanelStub
import "KeyboardLogic.js" as Logic

        Column {
  id: pageRoot
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
  property var keyCatcher
  // Exposed to PanelContent: immediate refresh and read-failure state.
  property var probeRef: probe

  // Page-owned collector: this page's slice of the machine, sampled only
  // while the page is visible and the panel is open.
  readonly property var stats: probe.stats

  KeyboardProbe {
    id: probe
    intervalSec: pageRoot.pp.pollSeconds > 0 ? pageRoot.pp.pollSeconds : 3
    active: pageRoot.visible && pageRoot.pp.opened === true
  }

          width: parent.width
          spacing: Style.space(8)
          visible: pageRoot.pp.tab === 7 && pageRoot.pp.ec !== null

          PanelSeparator { foreground: pageRoot.pp.foreground }

          PanelSectionHeader {
            text: strings.t("light.title")
            foreground: pageRoot.pp.foreground
            fontFamily: pageRoot.pp.fontFamily
          }

          GroupBox {
              panel: pageRoot.panel
            width: parent.width

            Row {
              id: zoneRow
              width: parent.width
              spacing: Style.space(6)
              visible: Logic.lightZones(pageRoot.stats).length > 0

              Repeater {
                model: Logic.lightZones(pageRoot.stats)
                Button {
                  required property var modelData
                  height: Style.spacing.controlHeight
                  text: modelData.zone === 0 ? strings.t("light.zone0")
                    : modelData.zone === 1 ? strings.t("light.zone1") : strings.t("light.zone2")
                  fontSize: Style.font.caption
                  foreground: pageRoot.pp.foreground
                  fontFamily: pageRoot.pp.fontFamily
                  width: (zoneRow.width - zoneRow.spacing * 2) / 3
                  active: pageRoot.pp.lightZone === modelData.zone
                  onClicked: pageRoot.pp.lightZone = modelData.zone
                }
              }
            }

            Row {
              id: effectRow
              width: parent.width
              spacing: Style.space(3)
              visible: Logic.lightZones(pageRoot.stats).length > 0

              readonly property real cellWidth: (width - spacing * 7) / 8

              Repeater {
                model: [0, 1, 2, 3, 4, 5, 6, 7]
                Button {
                  required property var modelData
                  width: effectRow.cellWidth
                  height: Style.spacing.controlHeight
                  text: pageRoot.pp.effectLabel(modelData)
                  fontSize: Style.font.caption
                  foreground: pageRoot.pp.foreground
                  fontFamily: pageRoot.pp.fontFamily
                  bordered: true
                  active: pageRoot.pp.lightCurrent !== null && pageRoot.pp.lightCurrent.effect === modelData
                  onClicked: pageRoot.pp.setLight(modelData,
                    pageRoot.pp.lightCurrent ? pageRoot.pp.lightCurrent.brightness : 128,
                    pageRoot.pp.lightCurrent ? pageRoot.pp.lightCurrent.r : 255,
                    pageRoot.pp.lightCurrent ? pageRoot.pp.lightCurrent.g : 186,
                    pageRoot.pp.lightCurrent ? pageRoot.pp.lightCurrent.b : 0)
                }
              }
            }

            Row {
              id: brightnessRow
              width: parent.width
              spacing: Style.space(6)
              visible: Logic.lightZones(pageRoot.stats).length > 0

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
                  foreground: pageRoot.pp.foreground
                  fontFamily: pageRoot.pp.fontFamily
                  bordered: true
                  active: pageRoot.pp.lightCurrent !== null && pageRoot.pp.lightCurrent.brightness === modelData
                  onClicked: pageRoot.pp.setLight(pageRoot.pp.lightCurrent ? pageRoot.pp.lightCurrent.effect : 0, modelData,
                    pageRoot.pp.lightCurrent ? pageRoot.pp.lightCurrent.r : 255,
                    pageRoot.pp.lightCurrent ? pageRoot.pp.lightCurrent.g : 186,
                    pageRoot.pp.lightCurrent ? pageRoot.pp.lightCurrent.b : 0)
                }
              }
            }

            Row {
              id: colourRow
              width: parent.width
              spacing: Style.space(4)
              visible: Logic.lightZones(pageRoot.stats).length > 0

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
                  readonly property bool chosen: pageRoot.pp.lightCurrent !== null
                    && pageRoot.pp.lightCurrent.r === modelData.r
                    && pageRoot.pp.lightCurrent.g === modelData.g
                    && pageRoot.pp.lightCurrent.b === modelData.b
                  width: colourRow.cellWidth
                  height: Style.spacing.controlHeight
                  radius: Style.cornerRadius
                  color: Qt.rgba(modelData.r / 255, modelData.g / 255,
                                 modelData.b / 255, 1)
                  border.width: chosen ? 3 : (hover.containsMouse ? 2 : 0)
                  border.color: pageRoot.pp.foreground
                  Behavior on border.width {
                    NumberAnimation { duration: Style.duration(120) }
                  }

                  MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pageRoot.pp.setLight(
                      pageRoot.pp.lightCurrent ? pageRoot.pp.lightCurrent.effect : 0,
                      pageRoot.pp.lightCurrent ? pageRoot.pp.lightCurrent.brightness : 128,
                      colourButton.modelData.r, colourButton.modelData.g,
                      colourButton.modelData.b)
                  }
                }
              }
            }

            Button {
              width: parent.width
              height: Style.spacing.controlHeight
              text: pageRoot.pp.lightCurrent && pageRoot.pp.lightCurrent.brightness > 0
                ? strings.t("light.off") : strings.t("light.on")
              fontSize: Style.font.caption
              foreground: pageRoot.pp.foreground
              fontFamily: pageRoot.pp.fontFamily
              bordered: true
              onClicked: pageRoot.pp.toggleLight()
            }

            ToggleRow {
                panel: pageRoot.panel
              label: strings.t("light.kbdled")
              value: Logic.kbdledState(pageRoot.stats, pageRoot.pp.kbdledOverride) === 1
              helpText: strings.t("light.kbdledHint")
              onToggled: {
                var turningOn = Logic.kbdledState(pageRoot.stats, pageRoot.pp.kbdledOverride) !== 1
                pageRoot.pp.kbdledOverride = turningOn ? 1 : 0
                pageRoot.pp.sendEcCommand(turningOn ? "kbdled-on" : "kbdled-off")
              }
            }

            ToggleRow {
                panel: pageRoot.panel
              glyph: "\uf17a"   // the Windows key
              label: "键"
              onText: strings.t("light.winlockOn")
              offText: strings.t("light.winlockOff")
              value: Logic.winlockState(pageRoot.stats, pageRoot.pp.winlockOverride) === 1
              onToggled: {
                var turningOn = Logic.winlockState(pageRoot.stats, pageRoot.pp.winlockOverride) !== 1
                pageRoot.pp.winlockOverride = turningOn ? 1 : 0
                pageRoot.pp.sendEcCommand(turningOn ? "winlock-on" : "winlock-off")
              }
            }

            // A controller that stopped answering is reported, never hidden: the
            // bridge latches on the first error and stops writing for good.
            Text {
              width: parent.width
              visible: !!(Logic.lighting(pageRoot.stats) && Logic.lighting(pageRoot.stats).blocked)
              textFormat: Text.PlainText
              text: Logic.lighting(pageRoot.stats) && Logic.lighting(pageRoot.stats).blocked
                ? strings.t("light.blocked").arg(Logic.lighting(pageRoot.stats).blocked) : ""
              color: pageRoot.pp.urgent
              font.family: pageRoot.pp.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
            }


          }
        }
