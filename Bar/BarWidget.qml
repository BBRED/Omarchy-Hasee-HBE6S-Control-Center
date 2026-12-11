import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../Model.js" as Model
import "../lib"
import "../components"
import "BarLogic.js" as BarLogic

//! The top bar mark of the control center, extracted from Panel.qml.
//!
//! A self-contained bar widget: the WidgetButton with its two-group layout
//! (framed chips on a horizontal bar, glyphs on a vertical one), fed by its
//! own collector (BarProbe) so the figures stay warm while the panel is
//! closed.
//!
//! The root exposes the same properties Panel.qml provides in the bar —
//! `panel`, `bar`, `vertical`, `settings` — so it can be placed and driven
//! exactly like the panel's own mark. Formatting is delegated to the panel
//! when one is attached, so style and i18n stay identical; the figures come
//! from BarProbe, falling back to the panel's stats only while the first
//! sample is on its way.

Item {
  id: root

  // The panel this mark belongs to. Clicks toggle the panel; a right click
  // asks it to re-read. Its formatting helpers keep the style identical.
  property var panel

  // The bar surface this widget sits on, as Quickshell's bar widgets get it.
  property var bar

  // The widget's inline settings, same keys the settings page writes.
  property var settings: ({})

  readonly property bool vertical: bar ? bar.vertical : false

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  Format { id: formatLib }
  Readout { id: readoutLib }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("../i18n")
  }

  // ---------------------------------------------------------------- settings

  // Settings come from the panel's store when there is one, else from the
  // inline settings object given to this widget.
  function setting(name, fallback) {
    if (panel && typeof panel.setting === "function") return panel.setting(name, fallback)
    return BarLogic.setting(root.settings, name, fallback)
  }

  // ------------------------------------------------------------ formatting

  // The same helpers the panel root exposes, so the mark reads identically.
  function percent(value) { return formatLib.percent(value) }

  function degree(value) { return formatLib.degree(value) }

  function numbered(value, decimals) { return formatLib.numbered(value, decimals) }

  function heatColor(value, warm, hot) { return formatLib.heatColor(value, warm, hot, root.urgent, root.foreground) }

  // A short rate for the bar, where a whole "1.2 MB/s" does not fit.
  function shortRate(kb) { return readoutLib.shortRate(root, strings, kb) }

  // ------------------------------------------------------------------- data

  // The bar's own collector: only the groups the mark draws, on the bar's
  // own cadence, independent of the panel's open state.
  BarProbe {
    id: probe
    settings: root.settings
    switches: root.sw
    intervalSec: Math.max(1, Math.round(Number(setting("refreshIntervalSec", 3))))
  }

  // Bar figures come from the widget's own probe. Until the first sample
  // lands, the panel's last good reading fills in, so attaching the widget
  // to a running panel never blanks the mark.
  readonly property var stats: probe.stats || (panel && panel.stats ? panel.stats : null)

  readonly property var sw: {
    var resolved = BarLogic.switches(root.settings)
    // The panel's own resolved switches win when the panel is attached: it
    // reads the same shell store the settings page writes through.
    if (root.panel) {
      var keys = ["barCpu", "barCpuTemp", "barGpu", "barGpuTemp",
                  "barFan", "barMemory", "barNetwork"]
      for (var i = 0; i < keys.length; i++) {
        var v = root.panel[keys[i]]
        if (typeof v === "boolean") resolved[keys[i]] = v
      }
    }
    return resolved
  }

  // Bar-local derived state: the per-group shown flags and the figures.
  readonly property var mark: BarLogic.markState(root.stats, root.sw)

  readonly property var cpu: mark.cpu
  readonly property var gpu: mark.gpu
  readonly property var fan: mark.fan
  readonly property var memory: mark.memory
  readonly property var net: mark.net

  // The bar's glyphs carry a hint of their subject's colour: enough to tell
  // the groups apart at a glance, muted enough to sit in any theme.
  readonly property color cpuIconColour: Qt.rgba(0.42, 0.72, 0.98, 1)      // blue
  readonly property color gpuIconColour: Qt.rgba(0.64, 0.55, 0.94, 1)     // violet
  readonly property color fanIconColour: Qt.rgba(0.55, 0.78, 0.90, 1)     // ice blue
  readonly property color memoryIconColour: Qt.rgba(0.86, 0.69, 0.42, 1)  // sand

  // Line-chart colours: reading / downloading is green, writing / uploading
  // is amber, so the two series are told apart without a legend.
  readonly property color readColour: Qt.rgba(0.30, 0.80, 0.45, 1)
  readonly property color writeColour: Qt.rgba(0.98, 0.62, 0.18, 1)
  readonly property color netDownColour: readColour
  readonly property color netUpColour: writeColour

  readonly property real markWidth: Math.max(Style.bar.iconSlot, markRow.implicitWidth + Style.space(10))

  // A figure that is missing takes its column with it, so the two groups stay
  // together instead of showing a lone glyph.
  readonly property real groupSpacing: Style.space(9)

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // ---------------------------------------------------------------- mark UI

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    labelVisible: false
    hasVisualContent: true
    fixedWidth: root.vertical ? -1 : root.markWidth
    // The hover tip just names the control center; the panel carries the
    // live readings, not the tooltip.
    tooltipText: strings.t("panel.title")
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) {
        // The bar's own readout and the open panel's page are separate
        // collectors: refresh both, or the click leaves one of them stale.
        probe.refresh()
        if (root.panel && typeof root.panel.refreshAll === "function") root.panel.refreshAll()
      } else if (root.panel && typeof root.panel.toggle === "function") root.panel.toggle()
    }

    // Horizontal bar: one framed chip per component, its glyph and figures
    // inside, so the readout reads as a row of labelled tiles.
    Row {
      id: markRow
      visible: !root.vertical
      anchors.centerIn: parent
      spacing: root.groupSpacing
      scale: button.pressScale

      // The control-center mark leads the readout, so the widget still reads
      // as "open the panel" whatever the switches below are set to.
      MarkBox {
          panel: root
        Text {
          textFormat: Text.PlainText
          text: "\uDB82\uDE07"   // U+F0A07 nf-md-monitor_dashboard
          color: Commons.Color.accent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      // CPU: chip glyph, usage, temperature in one box.
      MarkBox {
          panel: root
        visible: root.mark.cpuGroupShown
        Text {
          textFormat: Text.PlainText
          text: "\uf2db"
          color: root.cpuIconColour
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }

        MarkSlot {
            panel: root
          visible: root.mark.cpuUsageShown
          widest: "100%"
          text: root.mark.cpuUsageShown ? root.percent(root.cpu.usage) : ""
          color: Model.level(root.cpu ? root.cpu.usage : null, 75, 90) >= 2 ? root.urgent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter

          Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
        }

        MarkSlot {
            panel: root
          visible: root.mark.cpuTempShown
          widest: "100\u00B0"
          text: root.mark.cpuTempShown ? root.degree(root.cpu.temp) : ""
          color: root.heatColor(root.cpu ? root.cpu.temp : null, 80, 90)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter

          Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
        }
      }

      // GPU: display glyph, usage, temperature in one box.
      MarkBox {
          panel: root
        visible: root.mark.gpuGroupShown
        Text {
          textFormat: Text.PlainText
          text: "\uf108"
          color: root.gpuIconColour
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }

        MarkSlot {
            panel: root
          visible: root.mark.gpuUsageShown
          widest: "100%"
          text: root.mark.gpuUsageShown ? root.percent(root.gpu.usage) : ""
          color: Model.level(root.gpu ? root.gpu.usage : null, 75, 90) >= 2 ? root.urgent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter

          Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
        }

        MarkSlot {
            panel: root
          visible: root.mark.gpuTempShown
          widest: "100\u00B0"
          text: root.mark.gpuTempShown ? root.degree(root.gpu.temp) : ""
          color: root.heatColor(root.gpu ? root.gpu.temp : null, 80, 90)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter

          Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
        }
      }

      // Fans: the two tachometers in one box.
      MarkBox {
          panel: root
        visible: root.mark.fanShown
        Text {
          textFormat: Text.PlainText
          text: "\uDB80\uDE10"   // U+F0210 nf-md-fan
          color: root.fanIconColour
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }

        MarkSlot {
            panel: root
          widest: "9999"
          text: root.mark.fanShown ? root.numbered(root.fan.rpm, 0) : ""
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      // Memory: the chip glyph beside the usage.
      MarkBox {
          panel: root
        visible: root.mark.memoryShown
        Text {
          textFormat: Text.PlainText
          text: "\uDB80\uDF5B"   // U+F035B nf-md-memory
          color: root.memoryIconColour
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }

        MarkSlot {
            panel: root
          widest: "100%"
          text: root.mark.memoryShown && root.memory ? root.percent(root.memory.usage) : ""
          color: Model.level(root.memory ? root.memory.usage : null, 75, 90) >= 2 ? root.urgent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      // Network: the globe, then the two directions with their arrows.
      MarkBox {
          panel: root
        visible: root.mark.netShown
        Text {
          textFormat: Text.PlainText
          text: "\uf0ac"
          color: root.netDownColour
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }

        Text {
          textFormat: Text.PlainText
          text: "\u2193"
          color: root.netDownColour
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }

        MarkSlot {
            panel: root
          widest: "999M"
          text: root.mark.netShown ? root.shortRate(root.net ? root.net.rxKb : null) : ""
          color: Commons.Util.alpha(root.foreground, 0.85)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }

        Text {
          textFormat: Text.PlainText
          text: "\u2191"
          color: root.netUpColour
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }

        MarkSlot {
            panel: root
          widest: "999M"
          text: root.mark.netShown ? root.shortRate(root.net ? root.net.txKb : null) : ""
          color: Commons.Util.alpha(root.foreground, 0.85)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }
      }
    }

    // Vertical bar: the slot is icon-sized, so only the glyphs fit.
    Column {
      id: markColumn
      visible: root.vertical
      anchors.centerIn: parent
      spacing: Style.space(1)
      scale: button.pressScale

      Text {
        textFormat: Text.PlainText
        text: "\uDB82\uDE07"   // U+F0A07 nf-md-monitor_dashboard
        color: Commons.Color.accent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        anchors.horizontalCenter: parent.horizontalCenter
      }

      Text {
        textFormat: Text.PlainText
        visible: root.cpu !== null
        text: "\uf2db"
        color: root.heatColor(root.cpu ? root.cpu.temp : null, 80, 90)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        anchors.horizontalCenter: parent.horizontalCenter
      }

      Text {
        textFormat: Text.PlainText
        visible: root.gpu !== null
        text: "\uf108"
        color: root.heatColor(root.gpu ? root.gpu.temp : null, 80, 90)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        anchors.horizontalCenter: parent.horizontalCenter
      }
    }

  }
}
