import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

  Rectangle {
  property var panel
    id: markBox
    // The caller lays out its glyph and values inside the row.
    default property alias content: contentRow.data
    width: contentRow.implicitWidth + Style.space(12)
    height: Style.space(20)
    radius: Style.space(4)
    color: Commons.Util.alpha(panel.foreground, 0.05)
    border.width: 1
    border.color: Commons.Util.alpha(panel.foreground, 0.14)
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined

    Row {
      id: contentRow
      anchors.centerIn: parent
      spacing: Style.space(4)
    }
  }
