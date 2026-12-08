import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../PanelStub.js" as PanelStub

  Text {
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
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
