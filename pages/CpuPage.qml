import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../components"

        Column {
  id: pageRoot
  property var panel
  property var keyCatcher
          width: parent.width
          spacing: Style.space(8)
          visible: panel.tab === 1

          PanelSeparator { foreground: panel.foreground }

          PanelSectionHeader {
            text: strings.t("panel.cpu")
            foreground: panel.foreground
            fontFamily: panel.fontFamily
          }

          // Temperature and frequency sit side by side as the first row,
          // right under the section title; when either card is missing its
          // partner takes the full width.
          Row {
            width: parent.width
            spacing: Style.space(6)

            readonly property real cellWidth: (width - spacing) / 2

            CardBox {
                panel: panel
              width: visible
                ? (panel.cpu !== null && panel.cpu.temp !== null ? parent.cellWidth : parent.width)
                : 0
              visible: panel.cpu !== null && panel.cpu.temp !== null

              Meter {
                  panel: panel
                label: strings.t("panel.temperature")
                value: panel.cpu && panel.cpu.temp !== null ? panel.celsius(panel.cpu.temp) : ""
                fraction: fill(panel.cpu ? panel.cpu.temp : null, 100)
                fillColor: heatColor(panel.cpu ? panel.cpu.temp : null, 80, 90)
              }
            }

            CardBox {
                panel: panel
              width: visible
                ? (panel.cpu !== null && panel.cpu.freqCur !== null ? parent.cellWidth : parent.width)
                : 0
              visible: panel.cpu !== null && panel.cpu.freqCur !== null

              Meter {
                  panel: panel
                label: strings.t("panel.frequency")
                value: panel.cpu && panel.cpu.freqCur !== null
                  ? numbered(panel.cpu.freqCur, 0)
                    + (panel.cpu.freqMax !== null
                      ? " / " + numbered(panel.cpu.freqMax, 0) : "") + " MHz"
                  : ""
                fraction: fill(panel.cpu ? panel.cpu.freqCur : null, panel.cpu && panel.cpu.freqMax !== null ? panel.cpu.freqMax : 1)
              }
            }
          }

          // 使用率 card: one bar per logical CPU, all on the same 0..100%
          // scale, plus the average across cores.
          CardBox {
              panel: panel
            width: parent.width
            visible: panel.perCore.length > 0 || (panel.cpu !== null && panel.cpu.usage !== null)

            Item {
              id: coreChart
              width: parent.width
              height: panel.perCore.length > 0 ? Style.space(44) : 0
              visible: panel.perCore.length > 0
              clip: true

              readonly property real gap: Style.space(2)
              readonly property real cellWidth: Math.max(1,
                (width - gap * Math.max(0, panel.perCore.length - 1)) / Math.max(1, panel.perCore.length))

              Row {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: coreChart.height
                spacing: coreChart.gap

                Repeater {
                  model: panel.perCore

                  Item {
                    required property var modelData
                    width: coreChart.cellWidth
                    height: coreChart.height

                    Rectangle {
                      width: parent.width
                      height: Math.max(2, parent.height * Math.max(0, Math.min(100,
                        typeof modelData.usage === "number" ? modelData.usage : 0)) / 100)
                      anchors.bottom: parent.bottom
                      radius: 1
                      color: Model.level(modelData.usage, 60, 85) >= 2 ? panel.urgent
                        : Model.level(modelData.usage, 60, 85) >= 1
                          ? Commons.Util.alpha(panel.foreground, 0.85)
                          : Commons.Util.alpha(panel.foreground, 0.4)
                    }
                  }
                }
              }
            }

            Meter {
                panel: panel
              visible: panel.cpu !== null && panel.cpu.usage !== null
              label: strings.t("panel.usage")
              value: panel.cpu && panel.cpu.usage !== null ? panel.percent(panel.cpu.usage) : ""
              fraction: fill(panel.cpu ? panel.cpu.usage : null, 100)
            }
          }

          // 负载 card: the three averages drawn against a fixed scale — the
          // top of the chart is every thread busy (load = thread count), so
          // the height alone tells busy from idle.
          CardBox {
              panel: panel
            width: parent.width
            visible: panel.loadHistory.length > 1

            Canvas {
              id: loadChart
              width: parent.width
              height: panel.loadHistory.length > 1 ? Style.space(72) : 0
              visible: panel.loadHistory.length > 1

              onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                var samples = panel.loadHistory
                if (samples.length < 2) return
                var cap = panel.cpu && panel.cpu.cores ? Math.max(1, panel.cpu.cores) : 1
                var top = 2
                var bottom = height - 10
                var usable = bottom - top
                var halfY = bottom - usable * 0.5
                // Zone backdrop: idle (bottom half) stays quiet, busy (top
                // half) is tinted, so a flat line at the bottom visibly reads
                // as "idle" rather than "chart broken".
                ctx.fillStyle = Commons.Util.alpha(panel.foreground, 0.04)
                ctx.fillRect(0, top, width, halfY - top)
                // Half-capacity reference: above this line half the threads
                // are busy; the top edge is fully saturated.
                ctx.strokeStyle = Commons.Util.alpha(panel.foreground, 0.20)
                ctx.lineWidth = 1
                ctx.setLineDash([4, 3])
                ctx.beginPath()
                ctx.moveTo(0, halfY)
                ctx.lineTo(width, halfY)
                ctx.stroke()
                ctx.setLineDash([])
                // 0 baseline.
                ctx.strokeStyle = Commons.Util.alpha(panel.foreground, 0.12)
                ctx.beginPath()
                ctx.moveTo(0, bottom)
                ctx.lineTo(width, bottom)
                ctx.stroke()
                ctx.lineWidth = Math.max(1, Style.space(1))
                var shades = [0.95, 0.6, 0.35]
                for (var s = 0; s < 3; s++) {
                  ctx.strokeStyle = Commons.Util.alpha(panel.foreground, shades[s])
                  ctx.beginPath()
                  for (var j = 0; j < samples.length; j++) {
                    var x = width * j / (samples.length - 1)
                    var value = typeof samples[j][s] === "number" ? samples[j][s] : 0
                    var y = bottom - usable * Math.min(1, value / cap)
                    if (j === 0) ctx.moveTo(x, y)
                    else ctx.lineTo(x, y)
                  }
                  ctx.stroke()
                }
                // Current 1-minute value: a dot at the right edge plus its
                // numeric label, so the state is legible even at 5% load.
                var last = load1()
                var lastY = bottom - usable * Math.min(1, last / cap)
                ctx.fillStyle = heatColor(last, cap * 0.5, cap * 0.9)
                ctx.beginPath()
                ctx.arc(width - 3, lastY, Math.max(2, Style.space(2)), 0, Math.PI * 2)
                ctx.fill()
                ctx.fillStyle = Commons.Util.alpha(panel.foreground, 0.65)
                ctx.font = (Style.font.caption || 10) + "px " + panel.fontFamily
                ctx.textAlign = "right"
                ctx.fillText(numbered(last, 2), width - 8,
                  Math.max(top + 10, Math.min(bottom - 3, lastY - 4)))
              }

              Connections {
                target: root
                function onLoadHistoryChanged() { loadChart.requestPaint() }
              }
            }

            // Capacity reading: current load against the thread count, the
            // same current / max pattern the other meters use.
            Meter {
                panel: panel
              visible: panel.loadHistory.length > 0
              label: strings.t("panel.load")
              value: panel.loadHistory.length > 0 && panel.cpu && panel.cpu.cores !== null
                ? numbered(load1(), 2) + " / " + numbered(panel.cpu.cores, 0)
                : panel.loadHistory.length > 0 ? numbered(load1(), 2) : ""
              split: panel.loadHistory.length > 0 && panel.cpu && panel.cpu.cores
                ? panel.percent(load1() / panel.cpu.cores * 100) : ""
              fraction: fill(load1(), panel.cpu && panel.cpu.cores ? panel.cpu.cores : 1)
              fillColor: heatColor(load1(),
                panel.cpu && panel.cpu.cores ? panel.cpu.cores * 0.5 : 1,
                panel.cpu && panel.cpu.cores ? panel.cpu.cores * 0.9 : 1)
            }

            // The numbers under the charts, in the same order as before.
            Text {
              visible: panel.loadHistory.length > 0
              textFormat: Text.PlainText
              text: {
                var _lang = strings.language
                var last = panel.loadHistory.length > 0 ? panel.loadHistory[panel.loadHistory.length - 1] : [0, 0, 0]
                return strings.t("values.loadSeries")
                  .arg(numbered(last[0], 2)).arg(numbered(last[1], 2)).arg(numbered(last[2], 2))
              }
              color: Commons.Util.alpha(panel.foreground, 0.6)
              font.family: panel.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          // The readings without a bar, in one card at the foot of the page:
          // shown only while the machine reports at least one of them, so an
          // empty card is never left behind.
          CardBox {
              panel: panel
            width: parent.width
            visible: panel.cpu !== null
              && (panel.cpu.cores !== null || panel.cpu.power !== null
                || panel.cpu.pl1 !== null || panel.cpu.pl2 !== null
                || panel.cpu.noTurbo !== null || panel.cpu.maxPerfPct !== null)

            StatRow {
                panel: panel
              visible: panel.cpu !== null && panel.cpu.cores !== null
              label: strings.t("panel.threads")
              value: panel.cpu && panel.cpu.cores !== null ? numbered(panel.cpu.cores, 0) : ""
            }

            StatRow {
                panel: panel
              visible: panel.cpu !== null && panel.cpu.power !== null
              label: strings.t("panel.cpuPower")
              value: panel.cpu && panel.cpu.power !== null ? watts(panel.cpu.power) : ""
            }

            StatRow {
                panel: panel
              visible: panel.cpu !== null && (panel.cpu.pl1 !== null || panel.cpu.pl2 !== null)
              label: strings.t("panel.powerLimits")
              value: panel.cpu
                ? strings.t("values.powerLimits")
                    .arg(panel.cpu.pl1 !== null ? numbered(panel.cpu.pl1, 0) : "\u2014")
                    .arg(panel.cpu.pl2 !== null ? numbered(panel.cpu.pl2, 0) : "\u2014")
                : ""
            }

            StatRow {
                panel: panel
              visible: panel.cpu !== null && (panel.cpu.noTurbo !== null || panel.cpu.maxPerfPct !== null)
              label: strings.t("panel.turbo")
              value: {
                var _lang = strings.language
                if (!panel.cpu) return ""
                var state = panel.cpu.noTurbo === true ? strings.t("panel.turboOff")
                  : panel.cpu.noTurbo === false ? strings.t("panel.turboOn") : ""
                var cap = panel.cpu.maxPerfPct !== null ? strings.t("values.cpuCap").arg(numbered(panel.cpu.maxPerfPct, 0)) : ""
                if (state !== "" && cap !== "") return state + " \u00b7 " + cap
                return state !== "" ? state : cap
              }
            }
          }
        }
