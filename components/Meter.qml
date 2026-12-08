import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../PanelStub.js" as PanelStub

  Item {
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
    id: meter
    property string label: ""
    property string value: ""
    property string split: ""
    property real fraction: 0
    property color fillColor: pp.foreground

    width: parent ? parent.width : 0
    implicitHeight: meterLabel.implicitHeight + Style.space(5) + Style.space(5)

    Text {
      id: meterLabel
      textFormat: Text.PlainText
      text: meter.label
      color: Commons.Util.alpha(pp.foreground, 0.6)
      font.family: pp.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Row {
      anchors.right: parent.right
      anchors.top: parent.top
      spacing: Style.space(6)

      Text {
        textFormat: Text.PlainText
        visible: meter.split !== ""
        text: meter.split
        color: Commons.Util.alpha(pp.foreground, 0.6)
        font.family: pp.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Text {
        textFormat: Text.PlainText
        text: meter.value
        color: meter.fillColor
        font.family: pp.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true

        Behavior on color { ColorAnimation { duration: Style.duration(200) } }
      }
    }

    Rectangle {
      id: meterTrack
      anchors.left: parent.left
      anchors.right: parent.right
      y: meterLabel.implicitHeight + Style.space(5)
      height: Style.space(5)
      radius: height / 2
      color: Commons.Util.alpha(pp.foreground, 0.12)

      Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        radius: parent.radius
        color: meter.fillColor
        width: parent.width * Math.max(0, Math.min(1, meter.fraction))

        Behavior on width {
          NumberAnimation { duration: Style.duration(240); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }
        Behavior on color { ColorAnimation { duration: Style.duration(200) } }
      }
    }
  }
