import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../PanelStub.js" as PanelStub

  Canvas {
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
    property var series: []
    property var colours: []
    property real floor: 1

    height: Style.space(38)
    onSeriesChanged: requestPaint()
    onColoursChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      if (!series || series.length === 0) return
      var first = series[0]
      if (!first || first.length < 2) return
      var peak = floor
      for (var s = 0; s < series.length; s++) {
        var values = series[s] || []
        for (var i = 0; i < values.length; i++)
          if (typeof values[i] === "number" && values[i] > peak) peak = values[i]
      }
      // baseline
      ctx.strokeStyle = Commons.Util.alpha(pp.foreground, 0.12)
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.moveTo(0, height - 1)
      ctx.lineTo(width, height - 1)
      ctx.stroke()
      ctx.lineWidth = Math.max(1, Style.space(1))
      for (var k = 0; k < series.length; k++) {
        var points = series[k] || []
        if (points.length < 2) continue
        ctx.strokeStyle = colours[k] ? colours[k] : pp.foreground
        ctx.beginPath()
        for (var j = 0; j < points.length; j++) {
          var x = width * j / (points.length - 1)
          var value = typeof points[j] === "number" ? points[j] : 0
          var y = (height - 2) - (height - 4) * Math.min(1, value / peak)
          if (j === 0) ctx.moveTo(x, y)
          else ctx.lineTo(x, y)
        }
        ctx.stroke()
      }
    }
  }
