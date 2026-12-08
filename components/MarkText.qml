import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../PanelStub.js" as PanelStub

  Text {
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
    textFormat: Text.PlainText
    font.family: pp.fontFamily
    font.pixelSize: Style.font.body
    font.bold: true
    anchors.verticalCenter: parent.verticalCenter
  }
