import QtQuick

// Text assembled from the current sample. The panel and its translation
// object are arguments so this helper has no hidden QML scope dependencies.
QtObject {
  function loadText(panel, strings) {
    var load = panel.cpu && panel.cpu.load ? panel.cpu.load : []
    var parts = []
    for (var i = 0; i < load.length; i++) parts.push(panel.numbered(load[i], 2))
    return parts.join("  ")
  }

  function mountForDrive(panel, strings, name) {
    var mounts = panel.disk && panel.disk.mounts ? panel.disk.mounts : []
    var best = null
    for (var i = 0; i < mounts.length; i++) {
      var mount = mounts[i]
      if (!mount || mount.drive !== name) continue
      if (best === null || (mount.totalGb || 0) > (best.totalGb || 0)) best = mount
    }
    return best
  }

  function vramText(panel, strings) {
    if (!panel.gpu || panel.gpu.vramUsed === null || panel.gpu.vramTotal === null) return ""
    var _lang = strings.language
    return strings.t("values.megabytesOf")
      .arg(panel.numbered(panel.gpu.vramUsed, 0))
      .arg(panel.numbered(panel.gpu.vramTotal, 0))
  }

  function fanMeterLabel(panel, strings, f, isSecond) {
    var _lang = strings.language
    if (!f) return ""
    if (f.role === "cpu") return strings.t("panel.cpuFan")
    if (f.role === "gpu") return strings.t("panel.gpuFan")
    return isSecond ? strings.t("panel.fan2")
      : (panel.fan2 !== null ? strings.t("panel.fan1") : strings.t("panel.fanSpeed"))
  }

  function fanMeterMode(panel, strings, f) {
    if (!f || !f.mode) return ""
    var _lang = strings.language
    if (f.mode === "max") return strings.t("panel.fanMax")
    if (f.mode === "auto") return strings.t("panel.fanAuto")
    return ""
  }

  function fanMeterValue(panel, strings, f) {
    if (!f || typeof f.rpm !== "number") return ""
    return strings.t("values.rpmPair")
      .arg(panel.numbered(f.rpm, 0))
      .arg(panel.numbered(panel.fanMaxRpm, 0))
      + " \u00b7 " + panel.percent(f.rpm / panel.fanMaxRpm * 100)
  }

  function load1(panel, strings) {
    return panel.loadHistory.length > 0 && typeof panel.loadHistory[panel.loadHistory.length - 1][0] === "number"
      ? panel.loadHistory[panel.loadHistory.length - 1][0] : 0
  }

  function batteryPowerText(panel, strings, b) {
    if (!b) return ""
    var _lang = strings.language
    var text = panel.batteryStateText(b.state)
    if (b.capacity !== null) text += " · " + panel.percent(b.capacity)
    if (typeof b.power === "number" && b.power > 0)
      text += " · " + panel.watts(b.power)
    return text
  }

  function systemPowerText(panel, strings) {
    var _lang = strings.language
    var b = panel.battery
    if (b && b.state === "discharging" && typeof b.power === "number" && b.power > 0)
      return panel.watts(b.power)
    var sum = 0
    var known = false
    if (panel.cpu && typeof panel.cpu.power === "number") { sum += panel.cpu.power; known = true }
    if (panel.gpu && typeof panel.gpu.power === "number") { sum += panel.gpu.power; known = true }
    return known ? panel.watts(sum) : ""
  }

  function fanText(panel, strings, f) {
    if (!f || f.rpm === null || f.rpm === undefined) return ""
    var _lang = strings.language
    var text = strings.t("values.rpm").arg(panel.numbered(f.rpm, 0))
    if (f.mode === "max") text += " \u00B7 " + strings.t("panel.fanMax")
    else if (f.mode === "auto") text += " \u00B7 " + strings.t("panel.fanAuto")
    return text
  }

  function effectLabel(panel, strings, effect) {
    var _lang = strings.language
    if (effect === 0) return strings.t("light.eff0")
    if (effect === 1) return strings.t("light.eff1")
    if (effect === 2) return strings.t("light.eff2")
    if (effect === 3) return strings.t("light.eff3")
    if (effect === 4) return strings.t("light.eff4")
    if (effect === 5) return strings.t("light.eff5")
    if (effect === 6) return strings.t("light.eff6")
    return strings.t("light.eff7")
  }

  function rateMb(panel, strings, value) {
    if (value === null || value === undefined) return "\u2014"
    if (value >= 1024) return strings.t("values.rateGb").arg(panel.numbered(value / 1024, value / 1024 < 10 ? 1 : 0))
    return strings.t("values.rateMb").arg(panel.numbered(value, value < 10 ? 1 : 0))
  }

  function shortRate(panel, strings, kb) {
    if (kb === null || kb === undefined) return ""
    if (kb >= 1048576) return panel.numbered(kb / 1048576, 1) + "G"
    if (kb >= 1024) return panel.numbered(kb / 1024, 1) + "M"
    return panel.numbered(kb, 0) + "K"
  }

  function rateKb(panel, strings, value) {
    if (value === null || value === undefined) return "\u2014"
    if (value >= 1024) return panel.rateMb(value / 1024)
    return strings.t("values.rateKb").arg(panel.numbered(value, value < 10 ? 1 : 0))
  }

  function rateMbAuto(panel, strings, value) {
    if (value === null || value === undefined) return "\u2014"
    if (value < 1) return panel.rateKb(value * 1024)
    return panel.rateMb(value)
  }

  function ratePairParts(panel, strings, firstValue, secondValue, firstFn, secondFn) {
    var parts = []
    if (firstValue !== null && firstValue !== undefined) {
      parts.push(["\u2193 ", panel.readColour.toString()])
      parts.push([firstFn(firstValue), "", true])
    }
    if (secondValue !== null && secondValue !== undefined) {
      if (parts.length > 0) parts.push(["   ", ""])
      parts.push(["\u2191 ", panel.writeColour.toString()])
      parts.push([secondFn(secondValue), "", true])
    }
    return parts
  }

  function batteryStateText(panel, strings, state) {
    var _lang = strings.language
    if (state === "fully-charged") return strings.t("battery.stateFull")
    if (state === "charging") return strings.t("battery.stateCharging")
    if (state === "discharging") return strings.t("battery.stateDischarging")
    if (state === "not-charging") return strings.t("battery.stateNotCharging")
    if (state === "empty") return strings.t("battery.stateEmpty")
    return strings.t("battery.stateUnknown")
  }

  function memoryText(panel, strings) {
    if (!panel.memory || panel.memory.usedGb === null || panel.memory.totalGb === null) return ""
    var _lang = strings.language
    return strings.t("values.gigabytesOf")
      .arg(panel.numbered(panel.memory.usedGb, 1))
      .arg(panel.numbered(panel.memory.totalGb, 1))
  }
}
