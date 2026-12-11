import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../components"
import "../../PanelStub.js" as PanelStub
import "PowerLogic.js" as PowerLogic

Column {
  id: pageRoot
  property var panel
  readonly property var pp: panel ?? PanelStub.stub()
  property var keyCatcher
  // Exposed to PanelContent: immediate refresh and read-failure state.
  property var probeRef: probe

  // Page-owned collector: the battery and power-source slices are sampled only
  // while the page is visible and the panel is open.
  property var stats: probe.stats

  PowerProbe {
    id: probe
    intervalSec: pageRoot.pp.pollSeconds > 0 ? pageRoot.pp.pollSeconds : 3
    active: pageRoot.visible && pageRoot.pp.opened === true
  }

  width: parent.width
  spacing: Style.space(8)
  visible: pageRoot.pp.tab === 8

  // ---------- Battery (extracted from components/PanelContent.qml) ----------
  Column {
    width: parent.width
    spacing: Style.space(8)
    visible: PowerLogic.hasBattery(pageRoot.stats)

    PanelSeparator { foreground: pageRoot.pp.foreground }

    PanelSectionHeader {
      text: strings.t("battery.title")
      foreground: pageRoot.pp.foreground
      fontFamily: pageRoot.pp.fontFamily
    }

    CardBox {
        panel: panel
      width: parent.width
      visible: PowerLogic.hasBattery(pageRoot.stats)

      Meter {
          panel: panel
        visible: PowerLogic.hasBattery(pageRoot.stats)
        label: strings.t("battery.level")
        value: PowerLogic.hasBattery(pageRoot.stats) ? pageRoot.pp.percent(pageRoot.stats.battery.capacity) : ""
        split: PowerLogic.hasBattery(pageRoot.stats) ? PowerLogic.batteryStateText(strings, pageRoot.stats.battery.state) : ""
        fraction: PowerLogic.hasBattery(pageRoot.stats) ? pageRoot.stats.battery.capacity / 100 : 0
      }
    }

    CardBox {
        panel: panel
      width: parent.width
      visible: PowerLogic.hasBattery(pageRoot.stats)

      StatRow {
          panel: panel
        visible: PowerLogic.hasBattery(pageRoot.stats) && pageRoot.stats.battery.power !== null
        label: strings.t("battery.power")
        value: PowerLogic.hasBattery(pageRoot.stats) && pageRoot.stats.battery.power !== null ? pageRoot.pp.watts(pageRoot.stats.battery.power) : ""
      }

      StatRow {
          panel: panel
        visible: PowerLogic.hasBattery(pageRoot.stats) && pageRoot.stats.battery.health !== null
        label: strings.t("battery.health")
        value: PowerLogic.hasBattery(pageRoot.stats) && pageRoot.stats.battery.health !== null ? pageRoot.pp.numbered(pageRoot.stats.battery.health, 1) + "%" : ""
      }

      StatRow {
          panel: panel
        visible: PowerLogic.hasBattery(pageRoot.stats) && pageRoot.stats.battery.cycles !== null
        label: strings.t("battery.cycles")
        value: PowerLogic.hasBattery(pageRoot.stats) && pageRoot.stats.battery.cycles !== null ? pageRoot.pp.numbered(pageRoot.stats.battery.cycles, 0) : ""
      }

      // Where the machine gets its power: the adapter or the pack.
      StatRow {
          panel: panel
        visible: pageRoot.stats && pageRoot.stats.ec !== null
        label: strings.t("cc.power")
        value: pageRoot.stats && pageRoot.stats.ec && pageRoot.stats.ec.power === 3 ? strings.t("cc.adapter") : strings.t("cc.battery")
      }
    }
  }
}
