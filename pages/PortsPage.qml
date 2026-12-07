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
          visible: panel.tab === 11

          PanelSeparator { foreground: panel.foreground }

          PanelSectionHeader {
            text: strings.t("tab.ports")
            foreground: panel.foreground
            fontFamily: panel.fontFamily
          }

          // One box per region of the chassis, its name above the frame.
          Repeater {
            model: panel.portRegions

            Item {
              required property var modelData

              width: parent.width
              height: regionColumn.implicitHeight + Style.space(10)

              readonly property var entries: panel.regionPorts(modelData)
              readonly property var regionData: panel.regionRows(modelData)

              Column {
                id: regionColumn
                width: parent.width
                spacing: Style.space(3)

                Text {
                  textFormat: Text.PlainText
                  text: panel.regionName(modelData)
                  color: Commons.Util.alpha(panel.foreground, 0.65)
                  font.family: panel.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                // The frame, drawn here rather than through GroupBox: an
                // inline component has its own scope, and the rows below
                // would lose the region they belong to.
                Rectangle {
                  width: parent.width
                  height: rowsColumn.implicitHeight + Style.space(20)
                  radius: Style.space(8)
                  color: Commons.Util.alpha(panel.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(panel.foreground, 0.22)

                  Column {
                    id: rowsColumn
                    x: Style.space(10)
                    y: Style.space(10)
                    width: parent.width - Style.space(20)
                    spacing: Style.space(4)

                    Repeater {
                      model: regionData.kept

                      Column {
                        required property var modelData

                        width: parent.width
                        spacing: Style.space(2)

                        StatRow {
                            panel: panel
                          width: parent.width
                          label: modelData.entry.label || modelData.entry.usb || modelData.entry.display || modelData.entry.ethernet || ""
                          // A USB socket lists its devices underneath; the
                          // row itself says nothing while something is
                          // attached. A display-only dock has its line below
                          // too. The others say what is plugged in.
                          value: modelData.devices.length > 0
                            ? ""
                            : (panel.entryDisplayText(modelData.entry) !== ""
                                ? "" : panel.portEntryText(modelData.entry))
                        }

                        Repeater {
                          model: modelData.devices

                          StatRow {
                              panel: panel
                            required property var modelData
                            width: parent.width
                            label: "\u21b3 " + modelData.name
                            value: panel.busText(modelData)
                          }
                        }

                        StatRow {
                            panel: panel
                          width: parent.width
                          visible: panel.entryDisplayText(modelData.entry) !== ""
                            || panel.entryDisplayModel(modelData.entry) !== ""
                          label: "\u21b3 " + (panel.entryDisplayModel(modelData.entry) !== ""
                            ? panel.entryDisplayModel(modelData.entry)
                            : strings.t("ports.display"))
                          value: panel.entryDisplayText(modelData.entry)
                        }
                      }
                    }

                    // The sockets nothing is in: one quiet line names them all.
                    StatRow {
                        panel: panel
                      width: parent.width
                      visible: regionData.emptyNames.length > 0
                      label: regionData.emptyNames.join(" · ")
                      value: regionData.kept.length > 0
                        ? strings.t("ports.empty")
                        : strings.t("ports.allEmpty")
                    }

                    Text {
                      width: parent.width
                      visible: entries.length === 0
                      textFormat: Text.PlainText
                      text: strings.t("ports.regionEmpty")
                      color: Commons.Util.alpha(panel.foreground, 0.45)
                      font.family: panel.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }
                }
              }
            }
          }

          // Sockets in use but not recorded in any region yet.
          GroupBox {
              panel: panel
            width: parent.width
            visible: panel.unmappedSockets.length > 0

            Text {
              textFormat: Text.PlainText
              text: strings.t("ports.unmapped")
              color: Commons.Util.alpha(panel.foreground, 0.65)
              font.family: panel.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Repeater {
              model: panel.unmappedSockets

              Column {
                required property var modelData

                width: parent.width
                spacing: Style.space(2)

                StatRow {
                    panel: panel
                  width: parent.width
                  label: modelData
                  value: ""
                }

                Repeater {
                  model: panel.socketDevices(modelData)

                  StatRow {
                      panel: panel
                    required property var modelData
                    width: parent.width
                    label: "\u21b3 " + modelData.name
                    value: panel.busText(modelData)
                  }
                }
              }
            }
          }
        }
