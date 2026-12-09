import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../components"
import "../Model.js" as Model
import "../PanelStub.js" as PanelStub

        Column {
  id: pageRoot
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
  property var keyCatcher
          width: parent.width
          spacing: Style.space(8)
          visible: pageRoot.pp.tab === 1

          PanelSeparator { foreground: pageRoot.pp.foreground }

          PanelSectionHeader {
            text: strings.t("panel.cpu")
            foreground: pageRoot.pp.foreground
            fontFamily: pageRoot.pp.fontFamily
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
                ? (pageRoot.pp.cpu !== null && pageRoot.pp.cpu.temp !== null ? parent.cellWidth : parent.width)
                : 0
              visible: pageRoot.pp.cpu !== null && pageRoot.pp.cpu.temp !== null

              Meter {
                  panel: panel
                label: strings.t("panel.temperature")
                value: pageRoot.pp.cpu && pageRoot.pp.cpu.temp !== null ? pageRoot.pp.celsius(pageRoot.pp.cpu.temp) : ""
                fraction: fill(pageRoot.pp.cpu ? pageRoot.pp.cpu.temp : null, 100)
                fillColor: heatColor(pageRoot.pp.cpu ? pageRoot.pp.cpu.temp : null, 80, 90)
              }
            }

            CardBox {
                panel: panel
              width: visible
                ? (pageRoot.pp.cpu !== null && pageRoot.pp.cpu.freqCur !== null ? parent.cellWidth : parent.width)
                : 0
              visible: pageRoot.pp.cpu !== null && pageRoot.pp.cpu.freqCur !== null

              Meter {
                  panel: panel
                label: strings.t("panel.frequency")
                value: pageRoot.pp.cpu && pageRoot.pp.cpu.freqCur !== null
                  ? numbered(pageRoot.pp.cpu.freqCur, 0)
                    + (pageRoot.pp.cpu.freqMax !== null
                      ? " / " + numbered(pageRoot.pp.cpu.freqMax, 0) : "") + " MHz"
                  : ""
                fraction: fill(pageRoot.pp.cpu ? pageRoot.pp.cpu.freqCur : null, pageRoot.pp.cpu && pageRoot.pp.cpu.freqMax !== null ? pageRoot.pp.cpu.freqMax : 1)
              }
            }
          }

          // 使用率 card: one bar per logical CPU, all on the same 0..100%
          // scale, plus the average across cores.
          CardBox {
              panel: panel
            width: parent.width
            visible: pageRoot.pp.perCore.length > 0 || (pageRoot.pp.cpu !== null && pageRoot.pp.cpu.usage !== null)

            Item {
              id: coreChart
              width: parent.width
              height: pageRoot.pp.perCore.length > 0 ? Style.space(44) : 0
              visible: pageRoot.pp.perCore.length > 0
              clip: true

              readonly property real gap: Style.space(2)
              readonly property real cellWidth: Math.max(1,
                (width - gap * Math.max(0, pageRoot.pp.perCore.length - 1)) / Math.max(1, pageRoot.pp.perCore.length))

              Row {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: coreChart.height
                spacing: coreChart.gap

                Repeater {
                  model: pageRoot.pp.perCore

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
                      color: Model.level(modelData.usage, 60, 85) >= 2 ? pageRoot.pp.urgent
                        : Model.level(modelData.usage, 60, 85) >= 1
                          ? Commons.Util.alpha(pageRoot.pp.foreground, 0.85)
                          : Commons.Util.alpha(pageRoot.pp.foreground, 0.4)
                    }
                  }
                }
              }
            }

            Meter {
                panel: panel
              visible: pageRoot.pp.cpu !== null && pageRoot.pp.cpu.usage !== null
              label: strings.t("panel.usage")
              value: pageRoot.pp.cpu && pageRoot.pp.cpu.usage !== null ? pageRoot.pp.percent(pageRoot.pp.cpu.usage) : ""
              fraction: fill(pageRoot.pp.cpu ? pageRoot.pp.cpu.usage : null, 100)
            }
          }

          // 负载 card: the three averages drawn against a fixed scale — the
          // top of the chart is every thread busy (load = thread count), so
          // the height alone tells busy from idle.
          CardBox {
              panel: panel
            width: parent.width
            visible: pageRoot.pp.loadHistory.length > 1

            Canvas {
              id: loadChart
              width: parent.width
              height: pageRoot.pp.loadHistory.length > 1 ? Style.space(72) : 0
              visible: pageRoot.pp.loadHistory.length > 1

              onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                var samples = pageRoot.pp.loadHistory
                if (samples.length < 2) return
                var cap = pageRoot.pp.cpu && pageRoot.pp.cpu.cores ? Math.max(1, pageRoot.pp.cpu.cores) : 1
                var top = 2
                var bottom = height - 10
                var usable = bottom - top
                var halfY = bottom - usable * 0.5
                // Zone backdrop: idle (bottom half) stays quiet, busy (top
                // half) is tinted, so a flat line at the bottom visibly reads
                // as "idle" rather than "chart broken".
                ctx.fillStyle = Commons.Util.alpha(pageRoot.pp.foreground, 0.04)
                ctx.fillRect(0, top, width, halfY - top)
                // Half-capacity reference: above this line half the threads
                // are busy; the top edge is fully saturated.
                ctx.strokeStyle = Commons.Util.alpha(pageRoot.pp.foreground, 0.20)
                ctx.lineWidth = 1
                ctx.setLineDash([4, 3])
                ctx.beginPath()
                ctx.moveTo(0, halfY)
                ctx.lineTo(width, halfY)
                ctx.stroke()
                ctx.setLineDash([])
                // 0 baseline.
                ctx.strokeStyle = Commons.Util.alpha(pageRoot.pp.foreground, 0.12)
                ctx.beginPath()
                ctx.moveTo(0, bottom)
                ctx.lineTo(width, bottom)
                ctx.stroke()
                ctx.lineWidth = Math.max(1, Style.space(1))
                var shades = [0.95, 0.6, 0.35]
                for (var s = 0; s < 3; s++) {
                  ctx.strokeStyle = Commons.Util.alpha(pageRoot.pp.foreground, shades[s])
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
                ctx.fillStyle = Commons.Util.alpha(pageRoot.pp.foreground, 0.65)
                ctx.font = (Style.font.caption || 10) + "px " + pageRoot.pp.fontFamily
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
              visible: pageRoot.pp.loadHistory.length > 0
              label: strings.t("panel.load")
              value: pageRoot.pp.loadHistory.length > 0 && pageRoot.pp.cpu && pageRoot.pp.cpu.cores !== null
                ? numbered(load1(), 2) + " / " + numbered(pageRoot.pp.cpu.cores, 0)
                : pageRoot.pp.loadHistory.length > 0 ? numbered(load1(), 2) : ""
              split: pageRoot.pp.loadHistory.length > 0 && pageRoot.pp.cpu && pageRoot.pp.cpu.cores
                ? pageRoot.pp.percent(load1() / pageRoot.pp.cpu.cores * 100) : ""
              fraction: fill(load1(), pageRoot.pp.cpu && pageRoot.pp.cpu.cores ? pageRoot.pp.cpu.cores : 1)
              fillColor: heatColor(load1(),
                pageRoot.pp.cpu && pageRoot.pp.cpu.cores ? pageRoot.pp.cpu.cores * 0.5 : 1,
                pageRoot.pp.cpu && pageRoot.pp.cpu.cores ? pageRoot.pp.cpu.cores * 0.9 : 1)
            }

            // The numbers under the charts, in the same order as before.
            Text {
              visible: pageRoot.pp.loadHistory.length > 0
              textFormat: Text.PlainText
              text: {
                var _lang = strings.language
                var last = pageRoot.pp.loadHistory.length > 0 ? pageRoot.pp.loadHistory[pageRoot.pp.loadHistory.length - 1] : [0, 0, 0]
                return strings.t("values.loadSeries")
                  .arg(numbered(last[0], 2)).arg(numbered(last[1], 2)).arg(numbered(last[2], 2))
              }
              color: Commons.Util.alpha(pageRoot.pp.foreground, 0.6)
              font.family: pageRoot.pp.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          // The readings without a bar, in one card at the foot of the page:
          // shown only while the machine reports at least one of them, so an
          // empty card is never left behind.
          CardBox {
              panel: panel
            width: parent.width
            visible: pageRoot.pp.cpu !== null
              && (pageRoot.pp.cpu.cores !== null || pageRoot.pp.cpu.power !== null
                || pageRoot.pp.cpu.pl1 !== null || pageRoot.pp.cpu.pl2 !== null
                || pageRoot.pp.cpu.noTurbo !== null || pageRoot.pp.cpu.maxPerfPct !== null)

            StatRow {
                panel: panel
              visible: pageRoot.pp.cpu !== null && pageRoot.pp.cpu.cores !== null
              label: strings.t("panel.threads")
              value: pageRoot.pp.cpu && pageRoot.pp.cpu.cores !== null ? numbered(pageRoot.pp.cpu.cores, 0) : ""
            }

            StatRow {
                panel: panel
              visible: pageRoot.pp.cpu !== null && pageRoot.pp.cpu.power !== null
              label: strings.t("panel.cpuPower")
              value: pageRoot.pp.cpu && pageRoot.pp.cpu.power !== null ? watts(pageRoot.pp.cpu.power) : ""
            }

            StatRow {
                panel: panel
              visible: pageRoot.pp.cpu !== null && (pageRoot.pp.cpu.pl1 !== null || pageRoot.pp.cpu.pl2 !== null)
              label: strings.t("panel.powerLimits")
              value: pageRoot.pp.cpu
                ? strings.t("values.powerLimits")
                    .arg(pageRoot.pp.cpu.pl1 !== null ? numbered(pageRoot.pp.cpu.pl1, 0) : "\u2014")
                    .arg(pageRoot.pp.cpu.pl2 !== null ? numbered(pageRoot.pp.cpu.pl2, 0) : "\u2014")
                : ""
            }

            StatRow {
                panel: panel
              visible: pageRoot.pp.cpu !== null && (pageRoot.pp.cpu.noTurbo !== null || pageRoot.pp.cpu.maxPerfPct !== null)
              label: strings.t("panel.turbo")
              value: {
                var _lang = strings.language
                if (!pageRoot.pp.cpu) return ""
                var state = pageRoot.pp.cpu.noTurbo === true ? strings.t("panel.turboOff")
                  : pageRoot.pp.cpu.noTurbo === false ? strings.t("panel.turboOn") : ""
                var cap = pageRoot.pp.cpu.maxPerfPct !== null ? strings.t("values.cpuCap").arg(numbered(pageRoot.pp.cpu.maxPerfPct, 0)) : ""
                if (state !== "" && cap !== "") return state + " \u00b7 " + cap
                return state !== "" ? state : cap
              }
            }
          }
        }
