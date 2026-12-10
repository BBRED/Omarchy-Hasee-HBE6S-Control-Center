import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../components"

// Free-floating copy of the panel, including drag, pin and resize controls.
PanelWindow {
  property var panel
  property var i18n
  property Component content
  id: floatPanel
  visible: panel.floating && panel.opened
  anchors { top: false; bottom: false; left: false; right: false }
  WlrLayershell.layer: panel.pinned ? WlrLayer.Overlay : WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
  exclusiveZone: -1
  color: "transparent"

  implicitWidth: panel.floatW
  implicitHeight: panel.floatH
  margins.left: panel.floatX
  margins.top: panel.floatY

  onVisibleChanged: {
    if (!visible) return
    var scr = floatPanel.screen
    if (!scr) return
    if (panel.floatX <= 0 && panel.floatY <= 0) {
      panel.floatX = Math.max(0, (scr.width - floatPanel.implicitWidth) / 2)
      panel.floatY = 80
    }
    panel.floatX = Math.max(0, Math.min(scr.width - floatPanel.implicitWidth, panel.floatX))
    panel.floatY = Math.max(0, Math.min(scr.height - floatPanel.implicitHeight, panel.floatY))
  }

  Rectangle {
    id: floatCard
    anchors.fill: parent
    radius: Style.space(10)
    color: Commons.Color.popups.background
    border.width: 1
    border.color: Commons.Color.popups.border
    clip: true

    // Drag handle: grab the strip and the window follows the pointer.
    Rectangle {
      id: dragStrip
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      height: Style.space(24)
      color: Commons.Util.alpha(panel.foreground, 0.07)

      Text {
        anchors.left: parent.left
        anchors.leftMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: i18n.t("panel.title")
        color: Commons.Util.alpha(panel.foreground, 0.6)
        font.family: panel.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
        width: parent.width - Style.space(180)
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.SizeAllCursor
        property real pressX: 0
        property real pressY: 0
        property real baseX: 0
        property real baseY: 0
        onPressed: function(mouse) {
          pressX = mouse.x; pressY = mouse.y
          baseX = panel.floatX; baseY = panel.floatY
        }
        onPositionChanged: function(mouse) {
          if (!pressed) return
          var scr = floatPanel.screen
          var maxX = scr ? scr.width : 4000
          var maxY = scr ? scr.height : 4000
          panel.floatX = Math.max(0, Math.min(maxX - floatPanel.implicitWidth, baseX + mouse.x - pressX))
          panel.floatY = Math.max(0, Math.min(maxY - floatPanel.implicitHeight, baseY + mouse.y - pressY))
        }
      }

      Row {
        anchors.right: parent.right
        anchors.rightMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(12)

        Text {
          textFormat: Text.PlainText
          text: panel.pinned ? i18n.t("panel.unpin") : i18n.t("panel.pin")
          color: panel.pinned ? Commons.Color.accent : Commons.Util.alpha(panel.foreground, 0.75)
          font.family: panel.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: panel.pinned = !panel.pinned
          }
        }

        Text {
          textFormat: Text.PlainText
          text: i18n.t("panel.embed")
          color: Commons.Util.alpha(panel.foreground, 0.75)
          font.family: panel.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: panel.embedFloating()
          }
        }

        Text {
          textFormat: Text.PlainText
          text: "X"
          color: Commons.Util.alpha(panel.foreground, 0.75)
          font.family: panel.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: panel.close()
          }
        }
      }
    }

    // Corner resize grip: drag to change the window size. The loader
    // content reflows with the size, since its height cap follows floatH.
    Rectangle {
      anchors.bottom: parent.bottom
      anchors.right: parent.right
      width: Style.space(18)
      height: Style.space(18)
      color: gripHover.containsMouse
        ? Commons.Util.alpha(panel.foreground, 0.14) : "transparent"

      HoverHandler { id: gripHover }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "<X>"
        color: Commons.Util.alpha(panel.foreground, gripHover.containsMouse ? 0.8 : 0.4)
        font.family: panel.fontFamily
        font.pixelSize: Style.font.caption
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.SizeFDiagCursor
        property real pressX: 0
        property real pressY: 0
        property real baseW: 0
        property real baseH: 0
        onPressed: function(mouse) {
          pressX = mouse.x; pressY = mouse.y
          baseW = panel.floatW; baseH = panel.floatH
        }
        onPositionChanged: function(mouse) {
          if (!pressed) return
          var scr = floatPanel.screen
          var maxX = (scr ? scr.width : 4000) - Style.space(40)
          var maxY = (scr ? scr.height : 4000) - Style.space(40)
          panel.floatW = Math.max(Style.space(420), Math.min(maxX, baseW + mouse.x - pressX))
          panel.floatH = Math.max(Style.space(360), Math.min(maxY, baseH + mouse.y - pressY))
          var scrW = scr ? scr.width : 4000
          var scrH = scr ? scr.height : 4000
          panel.floatX = Math.max(0, Math.min(scrW - panel.floatW, panel.floatX))
          panel.floatY = Math.max(0, Math.min(scrH - panel.floatH, panel.floatY))
        }
      }
    }

    Loader {
      anchors.top: dragStrip.bottom
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.margins: Style.space(6)
      sourceComponent: content
      focus: true
    }
  }
}
