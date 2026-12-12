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
    if (owner.tab === 7) {
      // The process page owns its table; its ListView is published as
      // procListRef because ids from page files are not visible here.
      var pl = processPage.procListRef
      if (!pl) return
      pl.contentY = Math.max(0,
        Math.min(pl.contentHeight - pl.height, pl.contentY + delta))
    } else {
      flick.contentY = Math.max(0,
        Math.min(flick.contentHeight - flick.height, flick.contentY + delta))
    }
  }

  onCloseRequested: owner.close()
  onTabRequested: function(direction) { owner.switchPanel(direction) }

  // The probe of the page on screen, found by the visible page root that
  // publishes one. Used for an immediate re-read and the read-failure line.
  readonly property var currentProbe: {
    var t = owner.tab
    for (var i = 0; i < column.children.length; i++) {
      var c = column.children[i]
      if (c && c.probeRef && c.visible) return c.probeRef
    }
    return null
  }

  function refreshCurrentPage() {
    if (currentProbe && typeof currentProbe.refreshNow === "function") currentProbe.refreshNow()
  }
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
          visible: owner.readFailed || (currentProbe !== null && currentProbe.readFailed)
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
          { id: 2, label: i18n.t("tab.igpu") },
          { id: 3, label: i18n.t("tab.gpu") },
          { id: 4, label: i18n.t("tab.memory") },
          { id: 5, label: i18n.t("tab.disk") },
          { id: 6, label: i18n.t("tab.network") },
          { id: 7, label: i18n.t("tab.process") },
          { id: 8, label: i18n.t("tab.keyboard") },
          { id: 9, label: i18n.t("tab.power") },
          { id: 10, label: i18n.t("tab.control") },
          { id: 11, label: i18n.t("tab.settings") },
          { id: 12, label: i18n.t("tab.ports") }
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
    // ---------- IgpuPage ----------
    IgpuPage {
      width: parent.width
      visible: owner.tab === 2
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- GpuPage ----------
    GpuPage {
      width: parent.width
      visible: owner.tab === 3
      panel: owner
      keyCatcher: keyCatcher
    }

    // ---------- ControlPage ----------
    ControlPage {
      width: parent.width
      visible: owner.tab === 10
      panel: owner
      keyCatcher: keyCatcher
    }

    // ---------- PowerPage ----------
    PowerPage {
      width: parent.width
      visible: owner.tab === 9
      panel: owner
      keyCatcher: keyCatcher
    }

    // ---------- DiskPage ----------
    DiskPage {
      width: parent.width
      visible: owner.tab === 5
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- NetworkPage ----------
    NetworkPage {
      width: parent.width
      visible: owner.tab === 6
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- KeyboardPage ----------
    KeyboardPage {
      width: parent.width
      visible: owner.tab === 8
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- ProcessPage ----------
    ProcessPage {
      id: processPage
      width: parent.width
      visible: owner.tab === 7
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- PortsPage ----------
    PortsPage {
      width: parent.width
      visible: owner.tab === 12
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- SettingsPage ----------
    SettingsPage {
      width: parent.width
      visible: owner.tab === 11
      panel: owner
      keyCatcher: keyCatcher
    }
    // ---------- MemoryPage ----------
    MemoryPage {
      width: parent.width
      visible: owner.tab === 4
      panel: owner
      keyCatcher: keyCatcher
    }
    }
  }
}
