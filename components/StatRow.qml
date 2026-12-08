import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../PanelStub.js" as PanelStub

  Row {
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
    id: statRow
    property string label: ""
    property string value: ""
    // With valueParts set, each entry is [text, colour, bold] so the arrows can
    // carry the series colours; a plain string value keeps the old behaviour.
    property var valueParts: []

    width: parent ? parent.width : 0
    spacing: Style.space(8)

    Text {
      id: statLabel
      // A long label (a mount point, a drive name) is elided instead of pushing
      // the value off the card.
      width: Math.min(implicitWidth, Math.max(0, statRow.width
        - (statRow.valueParts.length > 0 ? statValue.width : statValuePlain.width)
        - statRow.spacing * 2))
      textFormat: Text.PlainText
      text: statRow.label
      elide: Text.ElideRight
      color: Commons.Util.alpha(pp.foreground, 0.6)
      font.family: pp.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Item {
      // The spacer must measure whichever value widget is actually showing:
      // positioners skip invisible children, so measuring the hidden parts Row
      // here pushed plain values off the row's right edge and clipped them.
      width: Math.max(0, statRow.width - statLabel.width
        - (statRow.valueParts.length > 0 ? statValue.width : statValuePlain.width)
        - statRow.spacing * 2)
      height: 1
    }

    Row {
      id: statValue
      spacing: Style.space(3)
      // An invisible Row still lays out its children, so an empty parts list
      // would leave the plain value pushed off the row's right edge. Skip the
      // Row entirely when there are no parts.
      visible: statRow.valueParts.length > 0
      width: visible ? implicitWidth : 0

      Repeater {
        model: statRow.valueParts

        Text {
          required property var modelData
          textFormat: Text.PlainText
          text: modelData[0]
          // modelData[1] is a colour string; an empty entry means default.
          color: modelData.length > 1 && modelData[1] !== "" && modelData[1] !== undefined
            ? modelData[1] : pp.foreground
          font.family: pp.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: modelData.length > 2 && modelData[2] === true
        }
      }
    }

    Text {
      id: statValuePlain
      visible: statRow.valueParts.length === 0
      textFormat: Text.PlainText
      text: statRow.value
      color: pp.foreground
      font.family: pp.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
  }
