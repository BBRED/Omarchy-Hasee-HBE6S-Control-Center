import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

  Text {
  property var panel
    textFormat: Text.PlainText
    font.family: panel.fontFamily
    font.pixelSize: Style.font.body
    font.bold: true
    anchors.verticalCenter: parent.verticalCenter
  }
