import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../PanelStub.js" as PanelStub

  Rectangle {
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
    id: cardBox
    default property alias contents: cardContent.data
    readonly property real padding: Style.space(8)

    color: Commons.Util.alpha(pp.foreground, 0.06)
    radius: Style.space(8)
    border.width: 1
    border.color: Commons.Util.alpha(pp.foreground, 0.10)
    width: parent ? parent.width : 0
    height: cardContent.implicitHeight + padding * 2

    Column {
      id: cardContent
      x: cardBox.padding
      y: cardBox.padding
      width: cardBox.width - cardBox.padding * 2
      spacing: Style.space(4)
    }
  }
