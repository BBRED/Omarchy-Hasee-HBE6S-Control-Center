import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../components"
import "../Model.js" as Model
import "../pages"

// The shared card used by both the anchored panel and the floating window.
PanelKeyCatcher {
  property var owner
  property var i18n
  id: keyCatcher
  anchors.fill: parent
  // While the process search box holds focus its keys are text, not
  // panel shortcuts: typing "j" must not scroll the list.
  blocked: processPage.searchActive
  // The card is capped to what the screen can show; the rest scrolls, so a
  // section at the bottom is never simply unreachable.
  readonly property real fullHeight: column.implicitHeight
  implicitHeight: Math.min(fullHeight, Math.max(Style.space(320), owner.cardMaxHeight - Style.space(24)))

  // j/k and the arrow keys scroll the open page. The process table scrolls
  // inside its own list; every other page scrolls the card itself.
  function scrollRows(delta) {
    if (owner.tab === 6) {
      procList.contentY = Math.max(0,
        Math.min(procList.contentHeight - procList.height, procList.contentY + delta))
    } else {
      flick.contentY = Math.max(0,
        Math.min(flick.contentHeight - flick.height, flick.contentY + delta))
    }
  }

  onCloseRequested: owner.close()
  onTabRequested: function(direction) { owner.switchPanel(direction) }
  onMoveRequested: function(dx, dy) {
    if (dy !== 0) scrollRows(dy * Style.space(48))
  }
  onTextKey: function(text, modifiers) {
    if (text === "r" || text === "R") owner.refreshAll()
    if (text === "j") scrollRows(Style.space(48))
    if (text === "k") scrollRows(-Style.space(48))
  }

  Flickable {
    id: flick
    anchors.fill: parent
    contentWidth: width
    contentHeight: column.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // A click anywhere outside a text input hands the keys back to the
    // panel, so the search box drops its highlight and caret. The tap
    // handler coexists with flicking; the input itself eats its own
    // clicks, so focusing the box never goes through here.
    TapHandler {
      onTapped: keyCatcher.forceActiveFocus()
    }

    Text {
      // Only meaningful when the card is shorter than its content.
      visible: flick.contentHeight > flick.height + 1
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      text: "\u2195"
      color: Commons.Util.alpha(owner.foreground, 0.45)
      font.family: owner.fontFamily
      font.pixelSize: Style.font.body
    }

    Column {
      id: column
      width: flick.width
      spacing: Style.space(11)

    // ---------- Hero: title ----------
    Item {
      width: parent.width
      implicitHeight: heroLabels.implicitHeight

      Column {
        id: heroLabels
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        // Detach into a floating window: draggable, pinnable.
        Text {
          width: parent.width
          horizontalAlignment: Text.AlignRight
          textFormat: Text.PlainText
          text: i18n.t("panel.float")
          color: Commons.Color.accent
          font.family: owner.fontFamily
          font.pixelSize: Style.font.caption

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: owner.detachFloating()
          }
        }

        Text {
          textFormat: Text.PlainText
          text: i18n.t("panel.title")
          color: owner.foreground
          font.family: owner.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
          elide: Text.ElideRight
          width: parent.width
        }

        // No refresh line under the title; only a read failure is worth
        // showing there.
        Text {
          textFormat: Text.PlainText
          visible: owner.readFailed
          text: i18n.t("panel.readFailed")
          color: owner.urgent
          font.family: owner.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          width: parent.width
        }
      }

    }

    // ---------- Tabs ----------
    Flow {
      id: tabRow
      width: parent.width
      spacing: Style.space(3)

      readonly property real cellWidth: (width - spacing * 5) / 6

      Repeater {
        model: [
          { id: 0, label: i18n.t("tab.overview") },
          { id: 1, label: i18n.t("tab.cpu") },
          { id: 2, label: i18n.t("tab.gpu") },
          { id: 3, label: i18n.t("tab.memory") },
          { id: 4, label: i18n.t("tab.disk") },
          { id: 5, label: i18n.t("tab.network") },
          { id: 6, label: i18n.t("tab.process") },
          { id: 7, label: i18n.t("tab.keyboard") },
          { id: 8, label: i18n.t("tab.power") },
          { id: 9, label: i18n.t("tab.control") },
          { id: 10, label: i18n.t("tab.settings") },
          { id: 11, label: i18n.t("tab.ports") }
        ]
        Button {
          required property var modelData
          width: tabRow.cellWidth
          height: Style.spacing.controlHeight
          text: modelData.label
          fontSize: Style.font.caption
          foreground: owner.foreground
          fontFamily: owner.fontFamily
          bordered: true
          active: owner.tab === modelData.id
          // The keyboard tab asks the bridge for the current zone values:
          // each read is a report, so it only happens on demand.
          onClicked: {
            owner.setTabOnAll(modelData.id)
          }
        }
      }
    }
    // ---------- OverviewPage ----------
    OverviewPage {
      width: parent.width
      visible: owner.tab === 0
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- CpuPage ----------
    CpuPage {
      width: parent.width
      visible: owner.tab === 1
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- GpuPage ----------
    GpuPage {
      width: parent.width
      visible: owner.tab === 2
      panel: owner
      keyCatcher: keyCatcher
    }

    // ---------- Control center (the vendor app's modes and switches) ----
    Column {
      width: parent.width
      spacing: Style.space(8)
      visible: owner.ecWritable && owner.tab === 9

      PanelSectionHeader {
        text: i18n.t("cc.title")
        foreground: owner.foreground
        fontFamily: owner.fontFamily
      }

      GroupBox {
          panel: owner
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
            text: modelData === 1 ? i18n.t("cc.office")
              : modelData === 2 ? i18n.t("cc.gaming") : i18n.t("cc.turbo")
            fontSize: Style.font.bodySmall
            foreground: owner.foreground
            fontFamily: owner.fontFamily
            bordered: true
            active: owner.ec && owner.ec.mode === modelData
            enabled: modelData !== 3 || (owner.ec && owner.ec.power === 3)
            opacity: enabled ? 1 : 0.4
            tooltipText: modelData === 3 ? i18n.t("cc.turboNeedsAc") : ""
            onClicked: owner.setThermalMode(modelData)
          }
        }
      }

      Text {
        width: parent.width
        visible: owner.ec && owner.ec.power !== 3
        text: i18n.t("cc.turboNeedsAc")
        color: Commons.Util.alpha(owner.foreground, 0.55)
        font.family: owner.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      ToggleRow {
          panel: owner
        label: i18n.t("cc.fanfull")
        value: !!owner.ec && owner.ec.fanfull
        onToggled: owner.toggleFanFull()
      }

      }
    }
    // ---------- ControlPage ----------
    ControlPage {
      width: parent.width
      visible: owner.tab === 9
      panel: owner
      keyCatcher: keyCatcher
    }

    // ---------- Battery ----------
    Column {
      width: parent.width
      spacing: Style.space(8)
      visible: owner.battery !== null && owner.tab === 8

      PanelSeparator { foreground: owner.foreground }

      PanelSectionHeader {
        text: i18n.t("battery.title")
        foreground: owner.foreground
        fontFamily: owner.fontFamily
      }

      CardBox {
          panel: owner
        width: parent.width
        visible: owner.battery !== null

        Meter {
            panel: owner
          visible: owner.battery !== null
          label: i18n.t("battery.level")
          value: owner.battery ? owner.percent(owner.battery.capacity) : ""
          split: owner.battery ? batteryStateText(owner.battery.state) : ""
          fraction: owner.battery ? owner.battery.capacity / 100 : 0
        }
      }

      CardBox {
          panel: owner
        width: parent.width
        visible: owner.battery !== null

        StatRow {
            panel: owner
          visible: owner.battery !== null && owner.battery.power !== null
          label: i18n.t("battery.power")
          value: owner.battery && owner.battery.power !== null ? watts(owner.battery.power) : ""
        }

        StatRow {
            panel: owner
          visible: owner.battery !== null && owner.battery.health !== null
          label: i18n.t("battery.health")
          value: owner.battery && owner.battery.health !== null ? numbered(owner.battery.health, 1) + "%" : ""
        }

        StatRow {
            panel: owner
          visible: owner.battery !== null && owner.battery.cycles !== null
          label: i18n.t("battery.cycles")
          value: owner.battery && owner.battery.cycles !== null ? numbered(owner.battery.cycles, 0) : ""
        }

        // Where the machine gets its power: the adapter or the pack.
        StatRow {
            panel: owner
          visible: owner.ec !== null
          label: i18n.t("cc.power")
          value: owner.ec && owner.ec.power === 3 ? i18n.t("cc.adapter") : i18n.t("cc.battery")
        }
      }
    }
    // ---------- DiskPage ----------
    DiskPage {
      width: parent.width
      visible: owner.tab === 4
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- NetworkPage ----------
    NetworkPage {
      width: parent.width
      visible: owner.tab === 5
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- KeyboardPage ----------
    KeyboardPage {
      width: parent.width
      visible: owner.tab === 7
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- ProcessPage ----------
    ProcessPage {
      id: processPage
      width: parent.width
      visible: owner.tab === 6
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- PortsPage ----------
    PortsPage {
      width: parent.width
      visible: owner.tab === 11
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- SettingsPage ----------
    SettingsPage {
      width: parent.width
      visible: owner.tab === 10
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- MemoryPage ----------
    MemoryPage {
      width: parent.width
      visible: owner.tab === 3
      panel: owner
      keyCatcher: keyCatcher
    }
    }
  }
}
