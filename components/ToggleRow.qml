import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../PanelStub.js" as PanelStub

  Row {
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
    id: toggleRow
    property string label: ""
    // The label's colour, for a row whose state is worth colouring. The flag
    // says whether to use it: a colour can never be compared with a string
    // to mean "unset".
    property bool colouredLabel: false
    property color labelColour: Commons.Util.alpha(pp.foreground, 0.75)
    // The bar glyph this switch governs, so the page reads like the bar.
    property string glyph: ""
    property bool value: false
    property string onText: ""
    property string offText: ""
    // An optional question mark that opens a floating window with an
    // explanation. The anchor is published so the popup can find it.
    property string helpText: ""
    readonly property Item helpAnchor: helpButton
    signal toggled()

    width: parent ? parent.width : 0
    spacing: Style.space(8)

    // The label and its question mark travel together, so a row with a help
    // mark and one without still put the switch in the same place. The group
    // carries the row's own height so it centres without anchors, which a
    // Row does not allow.
    Row {
      id: toggleLabelGroup
      spacing: Style.space(4)
      height: toggleRow.height

      Text {
        visible: toggleRow.glyph !== ""
        textFormat: Text.PlainText
        text: toggleRow.glyph
        color: Commons.Util.alpha(pp.foreground, 0.55)
        font.family: pp.fontFamily
        font.pixelSize: Style.font.bodySmall
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: toggleLabel
        textFormat: Text.PlainText
        text: toggleRow.label
        color: toggleRow.colouredLabel
          ? toggleRow.labelColour : Commons.Util.alpha(pp.foreground, 0.75)
        font.family: pp.fontFamily
        font.pixelSize: Style.font.bodySmall
        anchors.verticalCenter: parent.verticalCenter
      }

      Rectangle {
        id: helpButton
        width: Style.space(16)
        height: Style.space(16)
        radius: width / 2
        visible: toggleRow.helpText !== ""
        // A Row places its children at the top, so the mark is centred on the
        // label by hand to sit on the same line as the text.
        y: Math.round((toggleLabelGroup.height - height) / 2)
        color: helpHover.containsMouse
          ? Commons.Util.alpha(pp.foreground, 0.30)
          : Commons.Util.alpha(pp.foreground, 0.14)
        border.width: 1
        border.color: Commons.Util.alpha(pp.foreground, 0.18)

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "?"
          color: Commons.Util.alpha(pp.foreground, 0.7)
          font.family: pp.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        // The hint is a tooltip: it shows while the pointer rests on the mark.
        MouseArea {
          id: helpHover
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
        }

        PanelToolTip {
          // The tooltip is centred on the mark, so it stays inside the screen.
          parent: helpHover
          x: Math.round((helpHover.width - implicitWidth) / 2)
          y: -implicitHeight - Style.space(4)
          visible: helpHover.containsMouse && toggleRow.helpText !== ""
          text: toggleRow.helpText
        }
      }
    }

    // The spacer takes exactly what is left of the row after the label group
    // and the switch, so the switch never spills past the card's right edge.
    Item {
      width: Math.max(0, toggleRow.width - toggleLabelGroup.width
        - toggleSwitch.width - toggleRow.spacing * 2)
      height: 1
    }

    Button {
      id: toggleSwitch
      width: Style.space(88)
      height: Style.spacing.controlHeight
      text: toggleRow.value
        ? (toggleRow.onText !== "" ? toggleRow.onText : strings.t("cc.on"))
        : (toggleRow.offText !== "" ? toggleRow.offText : strings.t("cc.off"))
      fontSize: Style.font.bodySmall
      foreground: pp.foreground
      fontFamily: pp.fontFamily
      bordered: true
      active: toggleRow.value
      onClicked: toggleRow.toggled()
    }
  }
