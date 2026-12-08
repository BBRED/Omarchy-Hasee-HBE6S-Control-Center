import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../PanelStub.js" as PanelStub

  Rectangle {
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
    id: groupBox
    default property alias contents: groupContent.data
    readonly property real padding: Style.space(10)

    color: Commons.Util.alpha(pp.foreground, 0.05)
    radius: Style.space(8)
    border.width: 1
    border.color: Commons.Util.alpha(pp.foreground, 0.22)
    width: parent ? parent.width : 0
    height: groupContent.implicitHeight + padding * 2

    Column {
      id: groupContent
      x: groupBox.padding
      y: groupBox.padding
      width: groupBox.width - groupBox.padding * 2
      spacing: Style.space(6)
    }
  }
