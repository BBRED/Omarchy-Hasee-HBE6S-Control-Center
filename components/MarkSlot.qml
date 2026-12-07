import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

  Text {
  property var panel
    id: markSlot
    property string widest: ""
    width: Math.max(implicitWidth, widestProbe.implicitWidth)
    horizontalAlignment: Text.AlignRight
    textFormat: Text.PlainText

    Text {
      id: widestProbe
      visible: false
      textFormat: Text.PlainText
      font: markSlot.font
      text: markSlot.widest
    }
  }
