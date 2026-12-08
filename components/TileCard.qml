import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../PanelStub.js" as PanelStub

  Rectangle {
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
    id: tile
    property string label: ""
    property string value: ""
    property real fraction: 0
    property color fillColor: pp.foreground

    width: parent ? parent.width : 0
    height: Math.min(width, Style.space(92))
    radius: Style.space(8)
    color: Commons.Util.alpha(pp.foreground, 0.06)
    border.width: 1
    border.color: Commons.Util.alpha(pp.foreground, 0.10)

    Text {
      id: tileLabel
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.space(8)
      textFormat: Text.PlainText
      text: tile.label
      elide: Text.ElideRight
      color: Commons.Util.alpha(pp.foreground, 0.6)
      font.family: pp.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Text {
      id: tileValue
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: tileLabel.bottom
      anchors.topMargin: Style.space(4)
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      textFormat: Text.PlainText
      text: tile.value
      elide: Text.ElideRight
      color: tile.fillColor
      font.family: pp.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
    }

    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.margins: Style.space(8)
      height: Style.space(5)
      radius: height / 2
      color: Commons.Util.alpha(pp.foreground, 0.12)

      Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        radius: parent.radius
        color: tile.fillColor
        width: parent.width * Math.max(0, Math.min(1, tile.fraction))

        Behavior on width {
          NumberAnimation { duration: Style.duration(240); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }
        Behavior on color { ColorAnimation { duration: Style.duration(200) } }
      }
    }
  }
