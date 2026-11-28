import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Bar readout for the machine: CPU and GPU usage and temperature at a glance,
// with the full picture (fan speed, video memory, power draw, load) one click
// away in the panel. Figures a machine cannot report are left out rather than
// drawn as zero, which is why every row here is bound to a null check.
//
// The mark is a WidgetButton with its own two-group layout instead of the
// built-in label, so each group keeps its glyph beside its own numbers.
Panel {
  id: root
  moduleName: "Hasee-HBE6S-Control-Center"
  ipcTarget: "Hasee-HBE6S-Control-Center"
  // manageIpc: false so this panel can own the single IPC handler for the
  // target, which is also where the refresh method lives.
  manageIpc: false

  property var stats: ({})
  property bool sampled: false
  property bool readFailed: false
  property bool queued: false
  // The card is paged: every section below carries the number of the tab it
  // belongs to, so one page fits the screen instead of a long scroll.
  // 0 overview (CPU/GPU/memory/disk/network/battery + fans), 1 CPU,
  // 2 GPU, 3 memory, 4 disk, 5 network, 6 processes, 7 keyboard lighting,
  // 8 power, 9 control center + display, 10 settings.
  property int tab: 0
  property string lastPayload: ""

  readonly property string scriptPath: decodePath(Qt.resolvedUrl("sysstat"))
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property bool vertical: bar ? bar.vertical : false

  readonly property int pollSeconds: Math.max(1, Math.round(Number(setting("refreshIntervalSec", 3))))
  // One poll costs an nvidia-smi call, so the bar reads every few seconds and
  // only the open panel, which someone is actually looking at, reads twice as
  // often.
  readonly property int pollInterval: opened ? Math.max(600, pollSeconds * 500) : pollSeconds * 1000

  readonly property string barFigures: {
    var v = String(setting("barFigures", "both"))
    return v === "usage" || v === "temperature" ? v : "both"
  }
  readonly property bool barUsage: barFigures !== "temperature"
  readonly property bool barTemperature: barFigures !== "usage"

  readonly property var cpu: stats && stats.cpu ? stats.cpu : null
  readonly property var gpu: stats && stats.gpu ? stats.gpu : null
  readonly property var fan: stats && stats.fan ? stats.fan : null
  readonly property var fan2: stats && stats.fan2 ? stats.fan2 : null
  // The vendor control-center state from the root EC bridge, when it is run.
  readonly property var ec: stats && stats.ec ? stats.ec : null
  readonly property var battery: stats && stats.battery ? stats.battery : null
  readonly property var lighting: root.ec && root.ec.lighting ? root.ec.lighting : null
  readonly property var lightZones: root.lighting ? root.lighting.zones : []
  property int lightZone: 0

  // The lighting values of the zone the user is editing, if the controller
  // reported them.
  readonly property var lightCurrent: {
    for (var i = 0; i < lightZones.length; i++)
      if (lightZones[i].zone === lightZone) return lightZones[i]
    return null
  }
  readonly property var disk: stats && stats.disk ? stats.disk : null
  readonly property var procs: stats && Array.isArray(stats.procs) ? stats.procs : []
  // The load average of the last 60 polls: [1 min, 5 min, 15 min] per sample,
  // which is what the load chart draws.
  property var loadHistory: []
  // I/O and network samples keyed by drive / interface name. These live on the
  // root because the overview repeaters rebuild their delegates on every poll;
  // a delegate cannot hold a series long enough to draw a line.
  property var driveIoHistory: ({})
  property var netRateHistory: ({})
  // The busiest read or write seen on any drive so far, which is the scale the
  // per-drive I/O bars use; it starts at 100 MB/s so light traffic is still
  // visible and grows to whatever the machine actually does.
  // Line-chart colours: reading / downloading is green, writing / uploading is
  // amber, so the two series are told apart without a legend.
  readonly property color readColour: Qt.rgba(0.30, 0.80, 0.45, 1)
  readonly property color writeColour: Qt.rgba(0.98, 0.62, 0.18, 1)
  // Fan tachometers report no maximum, so the overview meters scale against
  // this fixed ceiling: 7300 rpm, the board's full-speed spec.
  readonly property real fanMaxRpm: 7300
  // Per-logical-CPU usage, 0..100 each; the chart uses one bar per entry.
  readonly property var perCore: root.cpu && Array.isArray(root.cpu.perCore) ? root.cpu.perCore : []
  readonly property int perCorePeak: {
    var peak = 0
    for (var i = 0; i < root.perCore.length; i++) {
      var value = root.perCore[i] ? root.perCore[i].usage : null
      if (typeof value === "number" && value > peak) peak = value
    }
    return Math.round(peak)
  }
  readonly property var net: stats && stats.net ? stats.net : null
  readonly property var display: stats && stats.display ? stats.display : null
  // 0 standard, 1 eye shield, 2 night — derived from the night-light temperature.
  readonly property int displayMode: {
    var t = root.display && root.display.temperature !== null ? root.display.temperature : 0
    if (t === 0 || t >= 6000) return 0
    return t >= 4500 ? 1 : 2
  }
  readonly property bool ecWritable: !!(root.ec && root.ec.mode !== null)
  // The fan tachometer is in the EC and nothing could read it yet.
  readonly property bool ecFan: !!(stats && stats.ecFan === true)
  // The sudo-granted EC reader this plugin's installer puts in place.
  readonly property bool ecReader: !!(stats && stats.ecReader === true)
  readonly property string installerPath: decodePath(Qt.resolvedUrl("install-fan-reader"))
  readonly property string ecCommandPath: decodePath(Qt.resolvedUrl("ec-command"))
  readonly property string displayModePath: decodePath(Qt.resolvedUrl("display-mode"))
  readonly property string lightSetPath: decodePath(Qt.resolvedUrl("light-set"))
  readonly property string procKillPath: decodePath(Qt.resolvedUrl("proc-kill"))

  function setLight(effect, brightness, r, g, b) {
    if (lightProc.running) return
    lightProc.command = ["bash", lightSetPath, String(lightZone), String(effect),
      String(brightness), String(r), String(g), String(b), "3"]
    lightProc.running = true
    root.refreshBurst()
  }

  function lightOff() {
    if (lightProc.running) return
    lightProc.command = ["bash", lightSetPath, "off", String(lightZone)]
    lightProc.running = true
    root.refreshBurst()
  }

  // The kill button runs the helper rather than sending a signal from QML: it
  // refuses PID 1, kernel threads and other users' processes, and escalates
  // SIGTERM to SIGKILL only if the process is still there.
  function killProcess(pid) {
    if (!pid || pid <= 1) return
    if (killProc.running) return
    killProc.command = ["bash", procKillPath, String(pid)]
    killProc.running = true
  }

  function setDisplayMode(mode) {
    displayProc.command = ["bash", displayModePath, mode]
    displayProc.running = true
  }

  function screenOff() {
    let p = screenOffProc
    if (p.running) return
    // Hyprland 0.56's Lua API: dpms is a dispatcher object, so it has to go
    // through hl.dispatch with {state=...}. "hyprctl dispatch dpms off" is a
    // syntax error there and quietly does nothing.
    p.command = ["hyprctl", "eval", "hl.dispatch(hl.dsp.dpms{action=\"off\"})"]
    p.running = true
  }

  // Actions go to the root bridge as a file name in the user's inbox; nothing
  // here runs as root and there is no password prompt.
  function sendEcCommand(name) {
    if (ecCmdProc.running) return
    ecCmdProc.command = ["bash", ecCommandPath, name]
    ecCmdProc.running = true
    root.refreshBurst()
  }

  function setThermalMode(mode) {
    if (!root.ecWritable) return
    if (mode === 3 && root.ec && root.ec.power !== 3) return
    sendEcCommand("mode-" + mode)
  }

  function toggleFanFull() {
    if (!root.ec) return
    sendEcCommand(root.ec.fanfull ? "fanfull-off" : "fanfull-on")
  }

  readonly property var memory: stats && stats.memory ? stats.memory : null

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // ------------------------------------------------------------ formatting

  function decodePath(url) {
    var path = String(url || "")
    if (path.indexOf("file://") === 0) path = path.substring(7)
    try {
      path = decodeURIComponent(path)
    } catch (e) {
    }
    return path
  }

  function percent(value) {
    return value === null || value === undefined ? "" : Commons.I18n.formatNumber(value, 0) + "%"
  }

  function degree(value) {
    return value === null || value === undefined ? "" : Commons.I18n.formatNumber(value, 0) + "\u00B0"
  }

  function celsius(value) {
    return value === null || value === undefined ? "" : Commons.I18n.formatNumber(value, 0) + " \u00B0C"
  }

  function watts(value) {
    return value === null || value === undefined ? "" : Commons.I18n.formatNumber(value, 1) + " W"
  }

  function megabytes(value) {
    return value === null || value === undefined ? "" : Commons.I18n.formatNumber(value, 0) + " MB"
  }

  function numbered(value, decimals) {
    return Commons.I18n.formatNumber(value, decimals)
  }

  // A meter needs a 0..1 fill; a missing reading draws nothing.
  function fill(value, max) {
    return Model.fraction(value, max)
  }

  // Hot fills go urgent, warm ones stay in the foreground: the same rule the
  // shell uses for its own meters, without inventing a second palette.
  function heatColor(value, warm, hot) {
    return Model.level(value, warm, hot) >= 2 ? root.urgent : root.foreground
  }

  function loadText() {
    var load = root.cpu && root.cpu.load ? root.cpu.load : []
    var parts = []
    for (var i = 0; i < load.length; i++) parts.push(numbered(load[i], 2))
    return parts.join("  ")
  }

  // The filesystem row that lives on a drive: the largest one when the same
  // disk carries several (/ and /boot), so a drive can be named after itself.
  function mountForDrive(name) {
    var mounts = root.disk && root.disk.mounts ? root.disk.mounts : []
    var best = null
    for (var i = 0; i < mounts.length; i++) {
      var mount = mounts[i]
      if (!mount || mount.drive !== name) continue
      if (best === null || (mount.totalGb || 0) > (best.totalGb || 0)) best = mount
    }
    return best
  }

  function vramText() {
    if (!root.gpu || root.gpu.vramUsed === null || root.gpu.vramTotal === null) return ""
    var _lang = strings.language
    return strings.t("values.megabytesOf")
      .arg(numbered(root.gpu.vramUsed, 0))
      .arg(numbered(root.gpu.vramTotal, 0))
  }

  // "2240 转/分", plus the cooling mode when the source knows it.
  // Role-based fan label for the overview meters, matching the CPU page.
  function fanMeterLabel(f, isSecond) {
    var _lang = strings.language
    if (!f) return ""
    if (f.role === "cpu") return strings.t("panel.cpuFan")
    if (f.role === "gpu") return strings.t("panel.gpuFan")
    return isSecond ? strings.t("panel.fan2")
      : (root.fan2 !== null ? strings.t("panel.fan1") : strings.t("panel.fanSpeed"))
  }

  // Fan status word: appended after the label so the label reads like
  // "CPU 风扇 · 自动"; the meter value carries rpm over max and percent.
  function fanMeterMode(f) {
    if (!f || !f.mode) return ""
    var _lang = strings.language
    if (f.mode === "max") return strings.t("panel.fanMax")
    if (f.mode === "auto") return strings.t("panel.fanAuto")
    return ""
  }

  // Overview fan reading: current over maximum rpm, then the percentage.
  function fanMeterValue(f) {
    if (!f || typeof f.rpm !== "number") return ""
    return strings.t("values.rpmPair")
      .arg(numbered(f.rpm, 0))
      .arg(numbered(root.fanMaxRpm, 0))
      + " \u00b7 " + root.percent(f.rpm / root.fanMaxRpm * 100)
  }

  // Latest 1-minute load from the rolling history.
  function load1() {
    return root.loadHistory.length > 0 && typeof root.loadHistory[root.loadHistory.length - 1][0] === "number"
      ? root.loadHistory[root.loadHistory.length - 1][0] : 0
  }

  // Battery reading: the state and charge beside the battery's own rate when
  // the pack is doing any work, either charging or discharging.
  function batteryPowerText(b) {
    if (!b) return ""
    var _lang = strings.language
    var text = root.batteryStateText(b.state)
    if (b.capacity !== null) text += " · " + root.percent(b.capacity)
    if (typeof b.power === "number" && b.power > 0)
      text += " · " + watts(b.power)
    return text
  }

  // Whole-machine power: while the pack is discharging its rate is already
  // the total the system draws from it; on the adapter, the CPU package plus
  // the GPU board is the reading we can guarantee.
  function systemPowerText() {
    var _lang = strings.language
    var b = root.battery
    if (b && b.state === "discharging" && typeof b.power === "number" && b.power > 0)
      return watts(b.power)
    var sum = 0
    var known = false
    if (root.cpu && typeof root.cpu.power === "number") { sum += root.cpu.power; known = true }
    if (root.gpu && typeof root.gpu.power === "number") { sum += root.gpu.power; known = true }
    return known ? watts(sum) : ""
  }

  function fanText(f) {
    if (!f || f.rpm === null || f.rpm === undefined) return ""
    var _lang = strings.language
    var text = strings.t("values.rpm").arg(numbered(f.rpm, 0))
    if (f.mode === "max") text += " \u00B7 " + strings.t("panel.fanMax")
    else if (f.mode === "auto") text += " \u00B7 " + strings.t("panel.fanAuto")
    return text
  }

  function effectLabel(effect) {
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

  // The entry's inline settings live in shell.json; the shell API merges a
  // whole object, so send the current settings with the one key changed.
  function saveSetting(name, value) {
    var next = ({})
    var current = root.settings || ({})
    for (var key in current) next[key] = current[key]
    next[name] = value
    // A bar widget reaches the shell surface through its bar (see the tray
    // widget); the id is this entry's module name.
    var api = root.bar && root.bar.shell ? root.bar.shell : null
    if (!api || typeof api.updateEntryInline !== "function") return false
    return api.updateEntryInline(root.moduleName, next) === true
  }

  function rateMb(value) {
    if (value === null || value === undefined) return "\u2014"
    if (value >= 1024) return strings.t("values.rateGb").arg(numbered(value / 1024, value / 1024 < 10 ? 1 : 0))
    return strings.t("values.rateMb").arg(numbered(value, value < 10 ? 1 : 0))
  }

  function rateKb(value) {
    if (value === null || value === undefined) return "\u2014"
    if (value >= 1024) return root.rateMb(value / 1024)
    return strings.t("values.rateKb").arg(numbered(value, value < 10 ? 1 : 0))
  }

  // Disk rates arrive in MB/s: below one MB/s show KB, above a GB/s show GB.
  function rateMbAuto(value) {
    if (value === null || value === undefined) return "\u2014"
    if (value < 1) return root.rateKb(value * 1024)
    return root.rateMb(value)
  }

  // Down/up or read/write pair with coloured arrows: green for download or
  // read, amber for upload or write, matching the chart series colours. Each
  // part is [text, colourString, bold]; colours go through as strings because
  // color objects do not survive the Repeater model round-trip reliably.
  function ratePairParts(firstValue, secondValue, firstFn, secondFn) {
    var parts = []
    if (firstValue !== null && firstValue !== undefined) {
      parts.push(["\u2193 ", root.readColour.toString()])
      parts.push([firstFn(firstValue), "", true])
    }
    if (secondValue !== null && secondValue !== undefined) {
      if (parts.length > 0) parts.push(["   ", ""])
      parts.push(["\u2191 ", root.writeColour.toString()])
      parts.push([secondFn(secondValue), "", true])
    }
    return parts
  }

  function batteryStateText(state) {
    var _lang = strings.language
    if (state === "fully-charged") return strings.t("battery.stateFull")
    if (state === "charging") return strings.t("battery.stateCharging")
    if (state === "discharging") return strings.t("battery.stateDischarging")
    if (state === "not-charging") return strings.t("battery.stateNotCharging")
    if (state === "empty") return strings.t("battery.stateEmpty")
    return strings.t("battery.stateUnknown")
  }

  function memoryText() {
    if (!root.memory || root.memory.usedGb === null || root.memory.totalGb === null) return ""
    var _lang = strings.language
    return strings.t("values.gigabytesOf")
      .arg(numbered(root.memory.usedGb, 1))
      .arg(numbered(root.memory.totalGb, 1))
  }

  // -------------------------------------------------------------- tooltip

  // Display columns of a string for the monospace tooltip: a CJK glyph takes
  // two columns, everything else one.
  function textColumns(text) {
    var columns = 0
    for (var i = 0; i < String(text).length; i++) {
      var code = String(text).charCodeAt(i)
      var wide = (code >= 0x1100 && code <= 0x115f)
        || (code >= 0x2e80 && code <= 0xa4cf)
        || (code >= 0xac00 && code <= 0xd7a3)
        || (code >= 0xf900 && code <= 0xfaff)
        || (code >= 0xfe30 && code <= 0xfe4f)
        || (code >= 0xff00 && code <= 0xff60)
        || (code >= 0xffe0 && code <= 0xffe6)
      columns += wide ? 2 : 1
    }
    return columns
  }

  function alignedLines(pairs) {
    var width = 0
    for (var i = 0; i < pairs.length; i++)
      width = Math.max(width, root.textColumns(pairs[i][0]))
    var lines = []
    for (var j = 0; j < pairs.length; j++) {
      var pad = ""
      for (var k = root.textColumns(pairs[j][0]); k < width; k++) pad += " "
      lines.push(pairs[j][0] + pad + "  " + pairs[j][1])
    }
    return lines.join("\n")
  }

  readonly property string tooltipText: {
    var _lang = strings.language
    if (root.stats === null || !root.sampled) {
      return root.readFailed ? strings.t("tooltip.failed") : strings.t("tooltip.reading")
    }
    var pairs = []
    var cpuParts = []
    if (root.cpu && root.cpu.usage !== null && root.barUsage) cpuParts.push(percent(root.cpu.usage))
    if (root.cpu && root.cpu.temp !== null) cpuParts.push(celsius(root.cpu.temp))
    if (cpuParts.length > 0) pairs.push([strings.t("name.cpu"), cpuParts.join(" \u00B7 ")])

    var gpuParts = []
    if (root.gpu && root.gpu.usage !== null && root.barUsage) gpuParts.push(percent(root.gpu.usage))
    if (root.gpu && root.gpu.temp !== null) gpuParts.push(celsius(root.gpu.temp))
    if (root.gpu && root.gpu.power !== null) gpuParts.push(watts(root.gpu.power))
    if (gpuParts.length > 0) pairs.push([strings.t("name.gpu"), gpuParts.join(" \u00B7 ")])

    if (root.fan) {
      var fanName = root.fan2 ? strings.t("name.fan1") : strings.t("name.fan")
      pairs.push([fanName, strings.t("values.rpm").arg(numbered(root.fan.rpm, 0))])
    }
    if (root.fan2) pairs.push([strings.t("name.fan2"), strings.t("values.rpm").arg(numbered(root.fan2.rpm, 0))])
    if (root.memory && root.memory.usage !== null) {
      var memText = strings.t("values.memoryUsage")
        .arg(percent(root.memory.usage))
        .arg(root.memory.usedGb === null ? "\u2014" : numbered(root.memory.usedGb, 1))
        .arg(root.memory.totalGb === null ? "\u2014" : numbered(root.memory.totalGb, 1))
      pairs.push([strings.t("name.memory"), memText])
    }
    if (pairs.length === 0) return strings.t("tooltip.failed")
    return root.alignedLines(pairs)
  }

  // ---------------------------------------------------------------- mark

  readonly property bool cpuUsageShown: root.barUsage && root.cpu !== null && root.cpu.usage !== null
  readonly property bool cpuTempShown: root.barTemperature && root.cpu !== null && root.cpu.temp !== null
  readonly property bool gpuUsageShown: root.barUsage && root.gpu !== null && root.gpu.usage !== null
  readonly property bool gpuTempShown: root.barTemperature && root.gpu !== null && root.gpu.temp !== null
  // The two components can be switched off on their own from the settings page.
  readonly property bool barCpu: setting("barShowCpu", true) !== false
  readonly property bool barGpu: setting("barShowGpu", true) !== false
  readonly property bool cpuGroupShown: barCpu && (cpuUsageShown || cpuTempShown)
  readonly property bool gpuGroupShown: barGpu && (gpuUsageShown || gpuTempShown)
  readonly property bool markShown: cpuGroupShown || gpuGroupShown

  readonly property real markWidth: Math.max(Style.bar.iconSlot, markRow.implicitWidth + Style.space(10))

  // A figure that is missing takes its column with it, so the two groups stay
  // together instead of showing a lone glyph.
  readonly property real groupSpacing: Style.space(9)

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // ------------------------------------------------------------ data flow

  function refresh() {
    if (proc.running) {
      queued = true
      return
    }
    queued = false
    proc.running = true
  }

  // An IPC refresh lands on one monitor's widget, so every instance of this
  // widget is asked to read again. Panel has no broadcast() of its own the way
  // BarWidget does, hence the lookup through the bar.
  function refreshAll() {
    var items = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : [root]
    for (var i = 0; i < items.length; i++) {
      if (items[i] && typeof items[i].refresh === "function") items[i].refresh()
    }
  }

  // Installing or removing the fan reader is a one-time admin action, so it
  // runs in a visible floating terminal where the password prompt belongs and
  // where the result is legible. The panel re-reads once it exits, and the
  // regular poll picks the new state up in the meantime.
  function manageFanReader(uninstall) {
    if (readerProc.running) return
    var path = "'" + installerPath.replace(/'/g, "'\\''") + "'"
    readerProc.command = [
      "omarchy-launch-floating-terminal-with-presentation",
      "sudo bash " + path + (uninstall ? " --uninstall" : "")
    ]
    readerProc.running = true
  }

  Process {
    id: readerProc
    onExited: function(exitCode) { Qt.callLater(root.refresh) }
  }

  Process {
    id: ecCmdProc
    onExited: function(exitCode) { root.refreshBurst() }
  }

  Process {
    id: displayProc
    onExited: function(exitCode) { root.refreshBurst() }
  }

  Process {
    id: screenOffProc
  }

  Process {
    id: killProc
    onExited: function(exitCode) { root.refreshBurst() }
  }

  Process {
    id: lightProc
    onExited: function(exitCode) { root.refreshBurst() }
  }

  // A command is picked up within ~0.2 s and republished at once, so read the
  // result a few times over the next second instead of waiting for one slow
  // tick: the buttons then flip almost as soon as the controller answers.
  property int burstLeft: 0
  function refreshBurst() {
    burstLeft = 5
    burstTimer.restart()
  }

  Timer {
    id: burstTimer
    interval: 260
    repeat: true
    onTriggered: {
      root.refresh()
      if (--root.burstLeft <= 0) stop()
    }
  }

  ShellIpc {
    target: "Hasee-HBE6S-Control-Center"

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): void { root.refreshAll() }
    // Select a page by number: 0 overview, 1 CPU, 2 GPU, 3 memory, 4 disk,
    // 5 network, 6 processes, 7 keyboard lighting, 8 power, 9 control center.
    // Selecting the keyboard page also asks the bridge for the zone values,
    // since reading them costs a report to the controller.
    // The settings page and a keybinding both go through these two.
    function tooltip(): string { return root.tooltipText || "" }
    function setRefresh(seconds: string): string {
      var n = Math.max(1, Math.min(60, parseInt(seconds, 10) || 0))
      return String(root.saveSetting("refreshIntervalSec", n))
    }
    function setBarFigure(mode: string): string {
      var m = ["both", "usage", "temperature"].indexOf(String(mode)) !== -1 ? String(mode) : "both"
      return String(root.saveSetting("barFigures", m))
    }
    function setTab(index: string): string {
      root.tab = Math.max(0, Math.min(10, parseInt(index, 10) || 0))
      if (root.tab === 7) root.sendEcCommand("light-refresh")
      return String(root.tab)
    }
    function payload(): string { return root.lastPayload }
    // Same two actions the fan section's buttons run, for a keybinding or a
    // script: the terminal asks for the password, so nothing happens silently.
    // Same actions the control-center buttons run, for a keybinding or a script.
    function setMode(mode: string): string { root.setThermalMode(parseInt(mode, 10)); return "ok" }
    function fanFull(on: string): string { root.sendEcCommand(on === "true" ? "fanfull-on" : "fanfull-off"); return "ok" }
    function aou(on: string): string { root.sendEcCommand(on === "true" ? "aou-on" : "aou-off"); return "ok" }
    function oc(on: string): string { root.sendEcCommand(on === "true" ? "oc-on" : "oc-off"); return "ok" }
    function displayMode(mode: string): string { root.setDisplayMode(mode); return "ok" }
    function screenOff(): void { root.screenOff() }
    function installReader(): void { root.manageFanReader(false) }
    function uninstallReader(): void { root.manageFanReader(true) }
  }

  Process {
    id: proc
    command: [root.scriptPath]
    stdout: StdioCollector {
      id: procOut
      waitForEnd: true
    }
    onExited: function(exitCode) {
      if (root.queued) {
        root.queued = false
        root.refresh()
      }
      if (exitCode !== 0) {
        // A failed poll keeps the last good readings on screen; only a session
        // that never got a reading admits the failure.
        if (!root.sampled) root.readFailed = true
        return
      }
      root.lastPayload = String(procOut.text || "")
      var parsed = Model.parseStats(procOut.text)
      if (!parsed) {
        if (!root.sampled) root.readFailed = true
        return
      }
      // The load chart needs history, so every sample is appended here; the
      // chart itself only ever reads this array.
      var load = parsed && parsed.cpu ? parsed.cpu.load : null
      if (Array.isArray(load) && load.length === 3 && typeof load[0] === "number") {
        var history = root.loadHistory.slice()
        history.push([load[0], load[1], load[2]])
        while (history.length > 60) history.shift()
        root.loadHistory = history
      }
      // Append one sample per physical drive (read, write) and one per network
      // interface (download, upload). Reassign the maps so bindings update.
      var drives = parsed && parsed.disk && Array.isArray(parsed.disk.drives) ? parsed.disk.drives : []
      var ioMap = {}
      for (var oldDrive in root.driveIoHistory) ioMap[oldDrive] = root.driveIoHistory[oldDrive]
      for (var d = 0; d < drives.length; d++) {
        if (!drives[d] || !drives[d].name) continue
        var driveSamples = (ioMap[drives[d].name] || []).slice()
        driveSamples.push([drives[d].readMb || 0, drives[d].writeMb || 0])
        while (driveSamples.length > 60) driveSamples.shift()
        ioMap[drives[d].name] = driveSamples
      }
      root.driveIoHistory = ioMap

      var ifaces = parsed && parsed.net && Array.isArray(parsed.net.interfaces) ? parsed.net.interfaces : []
      var netMap = {}
      for (var oldIface in root.netRateHistory) netMap[oldIface] = root.netRateHistory[oldIface]
      for (var n = 0; n < ifaces.length; n++) {
        if (!ifaces[n] || !ifaces[n].name) continue
        var netSamples = (netMap[ifaces[n].name] || []).slice()
        netSamples.push([ifaces[n].rxKb || 0, ifaces[n].txKb || 0])
        while (netSamples.length > 60) netSamples.shift()
        netMap[ifaces[n].name] = netSamples
      }
      root.netRateHistory = netMap

      root.stats = parsed
      root.sampled = true
      root.readFailed = false
    }
  }

  Timer {
    id: poll
    interval: root.pollInterval
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  onPollIntervalChanged: poll.restart()

  // Opening the panel is a request for the current picture, not the one the
  // bar last fetched.
  onOpenedChanged: {
    if (opened) refresh()
  }

  // ---------------------------------------------------------------- mark UI

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    labelVisible: false
    hasVisualContent: true
    fixedWidth: root.vertical ? -1 : root.markWidth
    tooltipText: root.tooltipText
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) root.refreshAll()
      else root.toggle()
    }

    // Horizontal bar: glyph, usage, temperature per component.
    Row {
      id: markRow
      visible: !root.vertical
      anchors.centerIn: parent
      spacing: root.groupSpacing
      scale: button.pressScale

      Row {
        id: cpuGroup
        visible: root.cpuGroupShown
        spacing: Style.space(3)
        anchors.verticalCenter: parent.verticalCenter

        Text {
          textFormat: Text.PlainText
          text: "\uf2db"
          color: Commons.Util.alpha(root.foreground, 0.55)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }

        Text {
          textFormat: Text.PlainText
          visible: root.cpuUsageShown
          text: root.cpuUsageShown ? root.percent(root.cpu.usage) : ""
          color: Model.level(root.cpu ? root.cpu.usage : null, 75, 90) >= 2 ? root.urgent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter

          Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
        }

        Text {
          textFormat: Text.PlainText
          visible: root.cpuTempShown
          text: root.cpuTempShown ? root.degree(root.cpu.temp) : ""
          color: root.heatColor(root.cpu ? root.cpu.temp : null, 80, 90)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter

          Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
        }
      }

      Row {
        id: gpuGroup
        visible: root.gpuGroupShown
        spacing: Style.space(3)
        anchors.verticalCenter: parent.verticalCenter

        Text {
          textFormat: Text.PlainText
          text: "\uf108"
          color: Commons.Util.alpha(root.foreground, 0.55)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
        }

        Text {
          textFormat: Text.PlainText
          visible: root.gpuUsageShown
          text: root.gpuUsageShown ? root.percent(root.gpu.usage) : ""
          color: Model.level(root.gpu ? root.gpu.usage : null, 75, 90) >= 2 ? root.urgent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter

          Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
        }

        Text {
          textFormat: Text.PlainText
          visible: root.gpuTempShown
          text: root.gpuTempShown ? root.degree(root.gpu.temp) : ""
          color: root.heatColor(root.gpu ? root.gpu.temp : null, 80, 90)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          anchors.verticalCenter: parent.verticalCenter

          Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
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

  // --------------------------------------------------------------- panel

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(430))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      // The card is capped to what the screen can show; the rest scrolls, so a
      // section at the bottom is never simply unreachable.
      readonly property real fullHeight: column.implicitHeight
      implicitHeight: Math.min(fullHeight, Math.max(Style.space(320), panel.availableCardHeight - Style.space(24)))
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        if (dy !== 0) flick.contentY = Math.max(0,
          Math.min(flick.contentHeight - flick.height, flick.contentY + dy * Style.space(48)))
      }
      onTextKey: function(text, modifiers) {
        if (text === "r" || text === "R") root.refreshAll()
        if (text === "j") flick.contentY = Math.min(flick.contentHeight - flick.height, flick.contentY + Style.space(48))
        if (text === "k") flick.contentY = Math.max(0, flick.contentY - Style.space(48))
      }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Text {
          // Only meaningful when the card is shorter than its content.
          visible: flick.contentHeight > flick.height + 1
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          text: "\u2195"
          color: Commons.Util.alpha(root.foreground, 0.45)
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }

        Column {
          id: column
          width: flick.width
          spacing: Style.space(11)

        // ---------- Hero: title ----------
        Item {
          width: parent.width
          implicitHeight: heroLabels.implicitHeight

          Column {
            id: heroLabels
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Text {
              textFormat: Text.PlainText
              text: strings.t("panel.title")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
              width: parent.width
            }

            // No refresh line under the title; only a read failure is worth
            // showing there.
            Text {
              textFormat: Text.PlainText
              visible: root.readFailed
              text: strings.t("panel.readFailed")
              color: root.urgent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
              width: parent.width
            }
          }

        }

        // ---------- Tabs ----------
        Flow {
          id: tabRow
          width: parent.width
          spacing: Style.space(3)

          readonly property real cellWidth: (width - spacing * 5) / 6

          Repeater {
            model: [
              { id: 0, label: strings.t("tab.overview") },
              { id: 1, label: strings.t("tab.cpu") },
              { id: 2, label: strings.t("tab.gpu") },
              { id: 3, label: strings.t("tab.memory") },
              { id: 4, label: strings.t("tab.disk") },
              { id: 5, label: strings.t("tab.network") },
              { id: 6, label: strings.t("tab.process") },
              { id: 7, label: strings.t("tab.keyboard") },
              { id: 8, label: strings.t("tab.power") },
              { id: 9, label: strings.t("tab.control") },
              { id: 10, label: strings.t("tab.settings") }
            ]
            Button {
              required property var modelData
              width: tabRow.cellWidth
              height: Style.spacing.controlHeight
              text: modelData.label
              fontSize: Style.font.caption
              foreground: root.foreground
              fontFamily: root.fontFamily
              bordered: true
              active: root.tab === modelData.id
              // The keyboard tab asks the bridge for the current zone values:
              // each read is a report, so it only happens on demand.
              onClicked: {
                root.tab = modelData.id
                if (modelData.id === 7) root.sendEcCommand("light-refresh")
              }
            }
          }
        }

        // ---------- Overview ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.tab === 0

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("tab.overview")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          // The processor and the GPU share one row, each in its own card.
          Row {
            width: parent.width
            spacing: Style.space(8)

            CardBox {
              width: (parent.width - parent.spacing) / 2
              visible: root.cpu !== null && root.cpu.usage !== null

              Meter {
                label: strings.t("panel.cpu")
                value: root.cpu && root.cpu.usage !== null ? root.percent(root.cpu.usage) : ""
                split: root.cpu && root.cpu.temp !== null ? root.degree(root.cpu.temp) : ""
                fraction: fill(root.cpu ? root.cpu.usage : null, 100)
              }
            }

            CardBox {
              width: (parent.width - parent.spacing) / 2
              visible: root.gpu !== null

              Meter {
                label: strings.t("panel.gpu")
                value: root.gpu && root.gpu.usage !== null ? root.percent(root.gpu.usage) : ""
                split: root.gpu && root.gpu.temp !== null ? root.degree(root.gpu.temp) : ""
                fraction: fill(root.gpu ? root.gpu.usage : null, 100)
              }
            }
          }

          // The two fans share a row as square tiles: the processor fan on the
          // left, the graphics fan on the right.
          Row {
            width: parent.width
            spacing: Style.space(8)
            visible: root.fan !== null || root.fan2 !== null

            TileCard {
              width: (parent.width - parent.spacing) / 2
              visible: root.fan !== null
              label: fanMeterLabel(root.fan, false)
                + (root.fan ? " \u00b7 " + fanMeterMode(root.fan) : "")
              value: root.fan && typeof root.fan.rpm === "number"
                ? numbered(root.fan.rpm, 0) + " / " + numbered(root.fanMaxRpm, 0) : ""
              fraction: root.fan && typeof root.fan.rpm === "number"
                ? Math.max(0, Math.min(1, root.fan.rpm / root.fanMaxRpm)) : 0
            }

            TileCard {
              width: (parent.width - parent.spacing) / 2
              visible: root.fan2 !== null
              label: fanMeterLabel(root.fan2, true)
                + (root.fan2 ? " \u00b7 " + fanMeterMode(root.fan2) : "")
              value: root.fan2 && typeof root.fan2.rpm === "number"
                ? numbered(root.fan2.rpm, 0) + " / " + numbered(root.fanMaxRpm, 0) : ""
              fraction: root.fan2 && typeof root.fan2.rpm === "number"
                ? Math.max(0, Math.min(1, root.fan2.rpm / root.fanMaxRpm)) : 0
            }
          }

          CardBox {
            width: parent.width
            visible: root.memory !== null && root.memory.usage !== null

            Meter {
              label: strings.t("panel.memory")
              value: root.memory && root.memory.usage !== null ? root.percent(root.memory.usage) : ""
              split: memoryText()
              fraction: fill(root.memory ? root.memory.usage : null, 100)
            }
          }

          // Every physical drive by name and size, with that drive's own
          // read / write rate. The filesystem usage lives on the disk page.
          Repeater {
            model: root.disk && root.disk.drives ? root.disk.drives : []

            CardBox {
              id: driveBlock
              required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var ioHistory: root.driveIoHistory[driveBlock.modelData.name] || []

              readonly property var mount: root.mountForDrive(modelData.name)

              // The usage meter, memory-style: used / total opposite the drive
              // name, the bar beneath it.
              Meter {
                width: parent.width
                label: driveBlock.modelData.name
                  + (driveBlock.modelData.sizeGb !== null ? " \u00b7 " + strings.t("values.gb").arg(numbered(driveBlock.modelData.sizeGb, 0)) : "")
                value: driveBlock.mount && driveBlock.mount.usedGb !== null && driveBlock.mount.totalGb !== null
                  ? strings.t("values.gbPair").arg(numbered(driveBlock.mount.usedGb, 1)).arg(numbered(driveBlock.mount.totalGb, 1))
                    + (driveBlock.mount.usage !== null ? " \u00b7 " + root.percent(driveBlock.mount.usage) : "")
                  : "\u2014"
                fraction: driveBlock.mount && typeof driveBlock.mount.usage === "number"
                  ? driveBlock.mount.usage / 100 : 0
              }

              // This drive's own read and write rates with coloured arrows:
              // read green, write amber, matching the chart below.
              StatRow {
                width: parent.width
                valueParts: ratePairParts(driveBlock.modelData.readMb, driveBlock.modelData.writeMb,
                  function(v) { return root.rateMbAuto(v) },
                  function(v) { return root.rateMbAuto(v) })
              }

              // Read (green) and write (amber) over the last samples.
              LineChart {
                width: parent.width
                visible: driveBlock.ioHistory.length > 1
                series: driveBlock.ioHistory.length > 1
                  ? [driveBlock.ioHistory.map(function(sample) { return sample[0] }),
                     driveBlock.ioHistory.map(function(sample) { return sample[1] })]
                  : []
                colours: [root.readColour, root.writeColour]
                floor: 1
              }
            }
          }

          Repeater {
            model: root.net && root.net.interfaces ? root.net.interfaces : []

            CardBox {
              id: netBlock
              required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var netHistory: root.netRateHistory[netBlock.modelData.name] || []

              StatRow {
                width: parent.width
                label: netBlock.modelData.name
                valueParts: ratePairParts(netBlock.modelData.rxKb, netBlock.modelData.txKb,
                  function(v) { return root.rateKb(v) },
                  function(v) { return root.rateKb(v) })
              }

              // Download (green) and upload (amber) over the last samples.
              LineChart {
                width: parent.width
                visible: netBlock.netHistory.length > 1
                series: netBlock.netHistory.length > 1
                  ? [netBlock.netHistory.map(function(sample) { return sample[0] }),
                     netBlock.netHistory.map(function(sample) { return sample[1] })]
                  : []
                colours: [root.readColour, root.writeColour]
                floor: 10
              }
            }
          }

          StatRow {
            visible: !root.net || !root.net.interfaces || root.net.interfaces.length === 0
            label: strings.t("net.down") + " / " + strings.t("net.up")
            value: root.rateKb(root.net ? root.net.rxKb : null) + " / "
              + root.rateKb(root.net ? root.net.txKb : null)
          }

          // The whole-machine draw closes the overview.
          CardBox {
            width: parent.width
            visible: systemPowerText() !== ""

            StatRow {
              width: parent.width
              label: strings.t("overview.power")
              value: systemPowerText()
            }
          }
        }

// ---------- CPU ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.tab === 1

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("panel.cpu")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          // 使用率 card: one bar per logical CPU, all on the same 0..100%
          // scale, plus the average across cores.
          CardBox {
            width: parent.width
            visible: root.perCore.length > 0 || (root.cpu !== null && root.cpu.usage !== null)

            Item {
              id: coreChart
              width: parent.width
              height: root.perCore.length > 0 ? Style.space(44) : 0
              visible: root.perCore.length > 0
              clip: true

              readonly property real gap: Style.space(2)
              readonly property real cellWidth: Math.max(1,
                (width - gap * Math.max(0, root.perCore.length - 1)) / Math.max(1, root.perCore.length))

              Row {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: coreChart.height
                spacing: coreChart.gap

                Repeater {
                  model: root.perCore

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
                      color: Model.level(modelData.usage, 60, 85) >= 2 ? root.urgent
                        : Model.level(modelData.usage, 60, 85) >= 1
                          ? Commons.Util.alpha(root.foreground, 0.85)
                          : Commons.Util.alpha(root.foreground, 0.4)
                    }
                  }
                }
              }
            }

            Meter {
              visible: root.cpu !== null && root.cpu.usage !== null
              label: strings.t("panel.usage")
              value: root.cpu && root.cpu.usage !== null ? root.percent(root.cpu.usage) : ""
              fraction: fill(root.cpu ? root.cpu.usage : null, 100)
            }
          }

          // 负载 card: the three averages drawn against a fixed scale — the
          // top of the chart is every thread busy (load = thread count), so
          // the height alone tells busy from idle.
          CardBox {
            width: parent.width
            visible: root.loadHistory.length > 1

            Canvas {
              id: loadChart
              width: parent.width
              height: root.loadHistory.length > 1 ? Style.space(72) : 0
              visible: root.loadHistory.length > 1

              onPaint: {
                var ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                var samples = root.loadHistory
                if (samples.length < 2) return
                var cap = root.cpu && root.cpu.cores ? Math.max(1, root.cpu.cores) : 1
                var top = 2
                var bottom = height - 10
                var usable = bottom - top
                var halfY = bottom - usable * 0.5
                // Zone backdrop: idle (bottom half) stays quiet, busy (top
                // half) is tinted, so a flat line at the bottom visibly reads
                // as "idle" rather than "chart broken".
                ctx.fillStyle = Commons.Util.alpha(root.foreground, 0.04)
                ctx.fillRect(0, top, width, halfY - top)
                // Half-capacity reference: above this line half the threads
                // are busy; the top edge is fully saturated.
                ctx.strokeStyle = Commons.Util.alpha(root.foreground, 0.20)
                ctx.lineWidth = 1
                ctx.setLineDash([4, 3])
                ctx.beginPath()
                ctx.moveTo(0, halfY)
                ctx.lineTo(width, halfY)
                ctx.stroke()
                ctx.setLineDash([])
                // 0 baseline.
                ctx.strokeStyle = Commons.Util.alpha(root.foreground, 0.12)
                ctx.beginPath()
                ctx.moveTo(0, bottom)
                ctx.lineTo(width, bottom)
                ctx.stroke()
                ctx.lineWidth = Math.max(1, Style.space(1))
                var shades = [0.95, 0.6, 0.35]
                for (var s = 0; s < 3; s++) {
                  ctx.strokeStyle = Commons.Util.alpha(root.foreground, shades[s])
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
                ctx.fillStyle = Commons.Util.alpha(root.foreground, 0.65)
                ctx.font = (Style.font.caption || 10) + "px " + root.fontFamily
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
              visible: root.loadHistory.length > 0
              label: strings.t("panel.load")
              value: root.loadHistory.length > 0 && root.cpu && root.cpu.cores !== null
                ? numbered(load1(), 2) + " / " + numbered(root.cpu.cores, 0)
                : root.loadHistory.length > 0 ? numbered(load1(), 2) : ""
              split: root.loadHistory.length > 0 && root.cpu && root.cpu.cores
                ? root.percent(load1() / root.cpu.cores * 100) : ""
              fraction: fill(load1(), root.cpu && root.cpu.cores ? root.cpu.cores : 1)
              fillColor: heatColor(load1(),
                root.cpu && root.cpu.cores ? root.cpu.cores * 0.5 : 1,
                root.cpu && root.cpu.cores ? root.cpu.cores * 0.9 : 1)
            }

            // The numbers under the charts, in the same order as before.
            Text {
              visible: root.loadHistory.length > 0
              textFormat: Text.PlainText
              text: {
                var _lang = strings.language
                var last = root.loadHistory.length > 0 ? root.loadHistory[root.loadHistory.length - 1] : [0, 0, 0]
                return strings.t("values.loadSeries")
                  .arg(numbered(last[0], 2)).arg(numbered(last[1], 2)).arg(numbered(last[2], 2))
              }
              color: Commons.Util.alpha(root.foreground, 0.6)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          CardBox {
            width: parent.width
            visible: root.cpu !== null && root.cpu.temp !== null

            Meter {
              label: strings.t("panel.temperature")
              value: root.cpu && root.cpu.temp !== null ? root.celsius(root.cpu.temp) : ""
              fraction: fill(root.cpu ? root.cpu.temp : null, 100)
              fillColor: heatColor(root.cpu ? root.cpu.temp : null, 80, 90)
            }
          }

          // Frequency gets the same bar as usage and temperature: the fill is
          // the current clock against the highest it can reach, shown as
          // current / max without a prefix.
          CardBox {
            width: parent.width
            visible: root.cpu !== null && root.cpu.freqCur !== null

            Meter {
              label: strings.t("panel.frequency")
              value: root.cpu && root.cpu.freqCur !== null
                ? numbered(root.cpu.freqCur, 0)
                  + (root.cpu.freqMax !== null
                    ? " / " + numbered(root.cpu.freqMax, 0) : "") + " MHz"
                : ""
              fraction: fill(root.cpu ? root.cpu.freqCur : null, root.cpu && root.cpu.freqMax !== null ? root.cpu.freqMax : 1)
            }
          }

          // The readings without a bar, in one card at the foot of the page:
          // shown only while the machine reports at least one of them, so an
          // empty card is never left behind.
          CardBox {
            width: parent.width
            visible: root.cpu !== null
              && (root.cpu.cores !== null || root.cpu.power !== null
                || root.cpu.pl1 !== null || root.cpu.pl2 !== null
                || root.cpu.noTurbo !== null || root.cpu.maxPerfPct !== null)

            StatRow {
              visible: root.cpu !== null && root.cpu.cores !== null
              label: strings.t("panel.threads")
              value: root.cpu && root.cpu.cores !== null ? numbered(root.cpu.cores, 0) : ""
            }

            StatRow {
              visible: root.cpu !== null && root.cpu.power !== null
              label: strings.t("panel.cpuPower")
              value: root.cpu && root.cpu.power !== null ? watts(root.cpu.power) : ""
            }

            StatRow {
              visible: root.cpu !== null && (root.cpu.pl1 !== null || root.cpu.pl2 !== null)
              label: strings.t("panel.powerLimits")
              value: root.cpu
                ? strings.t("values.powerLimits")
                    .arg(root.cpu.pl1 !== null ? numbered(root.cpu.pl1, 0) : "\u2014")
                    .arg(root.cpu.pl2 !== null ? numbered(root.cpu.pl2, 0) : "\u2014")
                : ""
            }

            StatRow {
              visible: root.cpu !== null && (root.cpu.noTurbo !== null || root.cpu.maxPerfPct !== null)
              label: strings.t("panel.turbo")
              value: {
                var _lang = strings.language
                if (!root.cpu) return ""
                var state = root.cpu.noTurbo === true ? strings.t("panel.turboOff")
                  : root.cpu.noTurbo === false ? strings.t("panel.turboOn") : ""
                var cap = root.cpu.maxPerfPct !== null ? strings.t("values.cpuCap").arg(numbered(root.cpu.maxPerfPct, 0)) : ""
                if (state !== "" && cap !== "") return state + " \u00b7 " + cap
                return state !== "" ? state : cap
              }
            }
          }
        }

        // ---------- GPU ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.tab === 2

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("panel.gpu")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          CardBox {
            width: parent.width
            visible: root.gpu !== null && root.gpu.usage !== null

            Meter {
              label: strings.t("panel.usage")
              value: root.gpu && root.gpu.usage !== null ? root.percent(root.gpu.usage) : ""
              fraction: fill(root.gpu ? root.gpu.usage : null, 100)
            }
          }

          CardBox {
            width: parent.width
            visible: root.gpu !== null && root.gpu.temp !== null

            Meter {
              label: strings.t("panel.temperature")
              value: root.gpu && root.gpu.temp !== null ? root.celsius(root.gpu.temp) : ""
              fraction: fill(root.gpu ? root.gpu.temp : null, 100)
              fillColor: heatColor(root.gpu ? root.gpu.temp : null, 80, 90)
            }
          }

          CardBox {
            width: parent.width
            visible: root.gpu !== null && root.gpu.vramTotal !== null

            Meter {
              label: strings.t("panel.vram")
              value: vramText()
              fraction: root.gpu && root.gpu.vramUsed !== null && root.gpu.vramTotal
                ? fill(root.gpu.vramUsed, root.gpu.vramTotal) : 0
            }
          }

          // Frequency: current clock against the highest it can reach, shown
          // as current / max. The fields come with the next Model.js update;
          // until the worker lands them the card stays hidden.
          CardBox {
            width: parent.width
            visible: root.gpu !== null && root.gpu.freqCur !== null

            Meter {
              label: strings.t("panel.frequency")
              value: root.gpu && root.gpu.freqCur !== null
                ? numbered(root.gpu.freqCur, 0)
                  + (root.gpu.freqMax !== null ? " / " + numbered(root.gpu.freqMax, 0) : "") + " MHz"
                : ""
              fraction: fill(root.gpu.freqCur, root.gpu.freqMax !== null ? root.gpu.freqMax : 1)
            }
          }

          // The identification and the readings without a bar, in one card at
          // the foot of the page: the no-GPU note or the model name, then the
          // power draw and its two limits.
          CardBox {
            width: parent.width

            Text {
              textFormat: Text.PlainText
              visible: root.gpu === null || root.gpu.name === ""
              text: strings.t("panel.noGpu")
              color: Commons.Util.alpha(root.foreground, 0.6)
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              wrapMode: Text.WordWrap
              width: parent.width
            }

            Text {
              textFormat: Text.PlainText
              visible: root.gpu !== null && root.gpu.name !== ""
              text: root.gpu ? root.gpu.name : ""
              color: Commons.Util.alpha(root.foreground, 0.75)
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
              width: parent.width
            }

            StatRow {
              visible: root.gpu !== null && root.gpu.power !== null
              label: strings.t("panel.power")
              value: root.gpu && root.gpu.power !== null ? watts(root.gpu.power) : ""
            }

            StatRow {
              visible: root.gpu !== null
                && (root.gpu.powerDefLimit !== null || root.gpu.powerMaxLimit !== null)
              label: strings.t("panel.powerLimits")
              value: root.gpu
                ? strings.t("values.powerLimits")
                    .arg(root.gpu.powerDefLimit !== null ? numbered(root.gpu.powerDefLimit, 0) : "\u2014")
                    .arg(root.gpu.powerMaxLimit !== null ? numbered(root.gpu.powerMaxLimit, 0) : "\u2014")
                : ""
            }
          }
        }

        // ---------- Control center (the vendor app's modes and switches) ----
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.ecWritable && root.tab === 9

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("cc.title")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Row {
            id: modeRow
            width: parent.width
            spacing: Style.space(6)

            readonly property real cellWidth: (width - spacing * 2) / 3

            Repeater {
              model: [1, 2, 3]
              Button {
                required property var modelData
                width: modeRow.cellWidth
                height: Style.spacing.controlHeight
                text: modelData === 1 ? strings.t("cc.office")
                  : modelData === 2 ? strings.t("cc.gaming") : strings.t("cc.turbo")
                fontSize: Style.font.bodySmall
                foreground: root.foreground
                fontFamily: root.fontFamily
                bordered: true
                active: root.ec && root.ec.mode === modelData
                enabled: modelData !== 3 || (root.ec && root.ec.power === 3)
                opacity: enabled ? 1 : 0.4
                tooltipText: modelData === 3 ? strings.t("cc.turboNeedsAc") : ""
                onClicked: root.setThermalMode(modelData)
              }
            }
          }

          Text {
            width: parent.width
            visible: root.ec && root.ec.power !== 3
            text: strings.t("cc.turboNeedsAc")
            color: Commons.Util.alpha(root.foreground, 0.55)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          ToggleRow {
            label: strings.t("cc.fanfull")
            value: !!root.ec && root.ec.fanfull
            onToggled: root.toggleFanFull()
          }

          ToggleRow {
            visible: root.ec && root.ec.oc !== null
            label: strings.t("cc.oc")
            value: !!root.ec && root.ec.oc !== null && root.ec.oc.core > 0
            onToggled: root.sendEcCommand(root.ec.oc && root.ec.oc.core > 0 ? "oc-off" : "oc-on")
          }
        }

        // ---------- Display ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.tab === 9

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("display.title")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Row {
            id: displayRow
            width: parent.width
            spacing: Style.space(6)

            readonly property real cellWidth: (width - spacing * 2) / 3

            Repeater {
              model: [0, 1, 2]
              Button {
                required property var modelData
                width: displayRow.cellWidth
                height: Style.spacing.controlHeight
                text: modelData === 0 ? strings.t("display.standard")
                  : modelData === 1 ? strings.t("display.eye") : strings.t("display.night")
                fontSize: Style.font.bodySmall
                foreground: root.foreground
                fontFamily: root.fontFamily
                bordered: true
                active: root.displayMode === modelData
                onClicked: root.setDisplayMode(modelData === 0 ? "standard" : (modelData === 1 ? "eye" : "night"))
              }
            }
          }

          Button {
            width: parent.width
            height: Style.spacing.controlHeight
            text: strings.t("display.screenOff")
            fontSize: Style.font.bodySmall
            foreground: root.foreground
            fontFamily: root.fontFamily
            bordered: true
            onClicked: root.screenOff()
          }
        }

        // ---------- Battery ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.battery !== null && root.tab === 8

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("battery.title")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          CardBox {
            width: parent.width
            visible: root.battery !== null

            Meter {
              visible: root.battery !== null
              label: strings.t("battery.level")
              value: root.battery ? root.percent(root.battery.capacity) : ""
              split: root.battery ? batteryStateText(root.battery.state) : ""
              fraction: root.battery ? root.battery.capacity / 100 : 0
            }
          }

          CardBox {
            width: parent.width
            visible: root.battery !== null

            StatRow {
              visible: root.battery !== null && root.battery.power !== null
              label: strings.t("battery.power")
              value: root.battery && root.battery.power !== null ? watts(root.battery.power) : ""
            }

            StatRow {
              visible: root.battery !== null && root.battery.health !== null
              label: strings.t("battery.health")
              value: root.battery && root.battery.health !== null ? numbered(root.battery.health, 1) + "%" : ""
            }

            StatRow {
              visible: root.battery !== null && root.battery.cycles !== null
              label: strings.t("battery.cycles")
              value: root.battery && root.battery.cycles !== null ? numbered(root.battery.cycles, 0) : ""
            }

            // Where the machine gets its power: the adapter or the pack.
            StatRow {
              visible: root.ec !== null
              label: strings.t("cc.power")
              value: root.ec && root.ec.power === 3 ? strings.t("cc.adapter") : strings.t("cc.battery")
            }
          }
        }

        // ---------- Disk ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.tab === 4

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("disk.title")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          // One card per physical drive: usage bar, read / write rates and
          // the chart, the same shape the overview uses.
          Repeater {
            model: root.disk && root.disk.drives ? root.disk.drives : []

            CardBox {
              id: diskDriveBlock
              required property var modelData

              readonly property var ioHistory: root.driveIoHistory[diskDriveBlock.modelData.name] || []
              readonly property var mount: root.mountForDrive(modelData.name)

              Meter {
                width: parent.width
                label: diskDriveBlock.modelData.name
                  + (diskDriveBlock.modelData.sizeGb !== null ? " \u00b7 " + strings.t("values.gb").arg(numbered(diskDriveBlock.modelData.sizeGb, 0)) : "")
                value: diskDriveBlock.mount && diskDriveBlock.mount.usedGb !== null && diskDriveBlock.mount.totalGb !== null
                  ? strings.t("values.gbPair").arg(numbered(diskDriveBlock.mount.usedGb, 1)).arg(numbered(diskDriveBlock.mount.totalGb, 1))
                    + (diskDriveBlock.mount.usage !== null ? " \u00b7 " + root.percent(diskDriveBlock.mount.usage) : "")
                  : "\u2014"
                fraction: diskDriveBlock.mount && typeof diskDriveBlock.mount.usage === "number"
                  ? diskDriveBlock.mount.usage / 100 : 0
              }

              StatRow {
                width: parent.width
                valueParts: ratePairParts(diskDriveBlock.modelData.readMb, diskDriveBlock.modelData.writeMb,
                  function(v) { return root.rateMbAuto(v) },
                  function(v) { return root.rateMbAuto(v) })
              }

              LineChart {
                width: parent.width
                visible: diskDriveBlock.ioHistory.length > 1
                series: diskDriveBlock.ioHistory.length > 1
                  ? [diskDriveBlock.ioHistory.map(function(sample) { return sample[0] }),
                     diskDriveBlock.ioHistory.map(function(sample) { return sample[1] })]
                  : []
                colours: [root.readColour, root.writeColour]
                floor: 1
              }
            }
          }

        }

        // ---------- Network ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.tab === 5

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("net.title")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          // Every source that is up, each with its own rates and chart.
          Repeater {
            model: root.net && root.net.interfaces ? root.net.interfaces : []

            CardBox {
              id: netPageBlock
              required property var modelData

              // Series are kept on the root: delegates are rebuilt each poll.
              readonly property var netHistory: root.netRateHistory[netPageBlock.modelData.name] || []

              StatRow {
                width: parent.width
                label: netPageBlock.modelData.name
                valueParts: ratePairParts(netPageBlock.modelData.rxKb, netPageBlock.modelData.txKb,
                  function(v) { return root.rateKb(v) },
                  function(v) { return root.rateKb(v) })
              }

              // Download (green) and upload (amber) over the last samples.
              LineChart {
                width: parent.width
                visible: netPageBlock.netHistory.length > 1
                series: netPageBlock.netHistory.length > 1
                  ? [netPageBlock.netHistory.map(function(sample) { return sample[0] }),
                     netPageBlock.netHistory.map(function(sample) { return sample[1] })]
                  : []
                colours: [root.readColour, root.writeColour]
                floor: 10
              }
            }
          }

          // Without an interface the totals still belong on screen.
          CardBox {
            width: parent.width
            visible: !root.net || !root.net.interfaces || root.net.interfaces.length === 0

            StatRow {
              width: parent.width
              visible: !root.net || !root.net.interfaces || root.net.interfaces.length === 0
              label: strings.t("net.down")
              value: root.rateKb(root.net ? root.net.rxKb : null)
            }

            StatRow {
              width: parent.width
              visible: !root.net || !root.net.interfaces || root.net.interfaces.length === 0
              label: strings.t("net.up")
              value: root.rateKb(root.net ? root.net.txKb : null)
            }
          }
        }

        // ---------- Keyboard lighting ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.tab === 7 && root.ec !== null

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("light.title")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Row {
            id: zoneRow
            width: parent.width
            spacing: Style.space(6)
            visible: root.lightZones.length > 0

            Repeater {
              model: root.lightZones
              Button {
                required property var modelData
                width: (zoneRow.width - zoneRow.spacing * 3) / 4
                height: Style.spacing.controlHeight
                text: modelData.zone === 0 ? strings.t("light.zone0")
                  : modelData.zone === 1 ? strings.t("light.zone1")
                  : modelData.zone === 2 ? strings.t("light.zone2") : strings.t("light.zone3")
                fontSize: Style.font.caption
                foreground: root.foreground
                fontFamily: root.fontFamily
                bordered: true
                active: root.lightZone === modelData.zone
                onClicked: root.lightZone = modelData.zone
              }
            }
          }

          Row {
            id: effectRow
            width: parent.width
            spacing: Style.space(3)
            visible: root.lightZones.length > 0

            readonly property real cellWidth: (width - spacing * 7) / 8

            Repeater {
              model: [0, 1, 2, 3, 4, 5, 6, 7]
              Button {
                required property var modelData
                width: effectRow.cellWidth
                height: Style.spacing.controlHeight
                text: root.effectLabel(modelData)
                fontSize: Style.font.caption
                foreground: root.foreground
                fontFamily: root.fontFamily
                bordered: true
                active: root.lightCurrent !== null && root.lightCurrent.effect === modelData
                onClicked: root.setLight(modelData,
                  root.lightCurrent ? root.lightCurrent.brightness : 128,
                  root.lightCurrent ? root.lightCurrent.r : 255,
                  root.lightCurrent ? root.lightCurrent.g : 186,
                  root.lightCurrent ? root.lightCurrent.b : 0)
              }
            }
          }

          Row {
            id: brightnessRow
            width: parent.width
            spacing: Style.space(6)
            visible: root.lightZones.length > 0

            readonly property real cellWidth: (width - spacing * 2) / 3

            Repeater {
              model: [64, 128, 255]
              Button {
                required property var modelData
                width: brightnessRow.cellWidth
                height: Style.spacing.controlHeight
                text: modelData === 64 ? strings.t("light.dim")
                  : modelData === 128 ? strings.t("light.mid") : strings.t("light.bright")
                fontSize: Style.font.caption
                foreground: root.foreground
                fontFamily: root.fontFamily
                bordered: true
                active: root.lightCurrent !== null && root.lightCurrent.brightness === modelData
                onClicked: root.setLight(root.lightCurrent ? root.lightCurrent.effect : 0, modelData,
                  root.lightCurrent ? root.lightCurrent.r : 255,
                  root.lightCurrent ? root.lightCurrent.g : 186,
                  root.lightCurrent ? root.lightCurrent.b : 0)
              }
            }
          }

          Row {
            id: colourRow
            width: parent.width
            spacing: Style.space(4)
            visible: root.lightZones.length > 0

            readonly property real cellWidth: (width - spacing * 6) / 7

            Repeater {
              model: [
                { r: 255, g: 255, b: 255 },
                { r: 255, g: 45, b: 45 },
                { r: 34, g: 197, b: 94 },
                { r: 59, g: 130, b: 246 },
                { r: 255, g: 186, b: 0 },
                { r: 168, g: 85, b: 247 },
                { r: 0, g: 0, b: 0 }
              ]
              Button {
                required property var modelData
                required property int index
                width: colourRow.cellWidth
                height: Style.spacing.controlHeight
                text: index === 6 ? "\u2715" : ""
                fontSize: Style.font.caption
                foreground: index === 6 ? root.foreground : Qt.rgba(0, 0, 0, 0)
                fontFamily: root.fontFamily
                bordered: true
                background: index === 6 ? "transparent" : Qt.rgba(modelData.r / 255, modelData.g / 255, modelData.b / 255, 1)
                tooltipText: index === 6 ? strings.t("light.off") : ""
                onClicked: {
                  if (index === 6) { root.lightOff(); return }
                  root.setLight(root.lightCurrent ? root.lightCurrent.effect : 0,
                    root.lightCurrent ? root.lightCurrent.brightness : 128,
                    modelData.r, modelData.g, modelData.b)
                }
              }
            }
          }

          ToggleRow {
            label: strings.t("light.kbdled")
            value: !!root.lighting && root.lighting.kbdled === 1
            onToggled: root.sendEcCommand(root.lighting && root.lighting.kbdled === 1 ? "kbdled-off" : "kbdled-on")
          }

          ToggleRow {
            label: strings.t("light.winlock")
            value: !!root.lighting && root.lighting.winlock === 1
            onToggled: root.sendEcCommand(root.lighting && root.lighting.winlock === 1 ? "winlock-off" : "winlock-on")
          }

          // A controller that stopped answering is reported, never hidden: the
          // bridge latches on the first error and stops writing for good.
          Text {
            width: parent.width
            visible: !!(root.lighting && root.lighting.blocked)
            textFormat: Text.PlainText
            text: root.lighting && root.lighting.blocked
              ? strings.t("light.blocked").arg(root.lighting.blocked) : ""
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          Button {
            width: parent.width
            height: Style.spacing.controlHeight
            text: strings.t("light.refresh")
            fontSize: Style.font.bodySmall
            foreground: root.foreground
            fontFamily: root.fontFamily
            bordered: true
            onClicked: root.sendEcCommand("light-refresh")
          }
        }

        // ---------- Processes ----------
        Column {
          id: procColumn
          width: parent.width
          spacing: Style.space(6)
          visible: root.tab === 6

          // The column widths of the table, shared by the header and the rows.
          readonly property real nameWidth: Style.space(78)
          readonly property real cpuWidth: Style.space(42)
          readonly property real memWidth: Style.space(54)
          readonly property real portWidth: Style.space(74)
          readonly property real netWidth: Style.space(72)

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("proc.title")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Text {
            width: parent.width
            visible: root.procs.length === 0
            textFormat: Text.PlainText
            text: strings.t("proc.empty")
            color: Commons.Util.alpha(root.foreground, 0.6)
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          // A table like a spreadsheet: a header row and one boxed cell per
          // column, so every figure sits in its own frame.
          Column {
            width: parent.width
            spacing: Style.space(2)
            visible: root.procs.length > 0

            // Header row.
            Row {
              width: parent.width
              spacing: Style.space(2)

              Repeater {
                model: [
                  { label: strings.t("proc.colName"), width: procColumn.nameWidth, align: Text.AlignLeft },
                  { label: strings.t("proc.colCpu"), width: procColumn.cpuWidth, align: Text.AlignRight },
                  { label: strings.t("proc.colMem"), width: procColumn.memWidth, align: Text.AlignRight },
                  { label: strings.t("proc.colPorts"), width: procColumn.portWidth, align: Text.AlignLeft },
                  { label: strings.t("proc.colNet"), width: procColumn.netWidth, align: Text.AlignRight }
                ]

                Rectangle {
                  required property var modelData
                  width: modelData.width
                  height: Style.space(18)
                  radius: Style.space(4)
                  color: Commons.Util.alpha(root.foreground, 0.10)
                  border.width: 1
                  border.color: Commons.Util.alpha(root.foreground, 0.16)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: modelData.label
                    horizontalAlignment: modelData.align
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    color: Commons.Util.alpha(root.foreground, 0.65)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }
              }
            }

            // One row per process.
            Repeater {
              model: root.procs

              Row {
                id: procRow
                required property var modelData
                width: parent.width
                spacing: Style.space(2)

                // The process name.
                Rectangle {
                  width: procColumn.nameWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: Commons.Util.alpha(root.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(root.foreground, 0.12)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: procRow.modelData.name
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                // CPU share of one core.
                Rectangle {
                  width: procColumn.cpuWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: Commons.Util.alpha(root.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(root.foreground, 0.12)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: procRow.modelData.cpu !== null ? numbered(procRow.modelData.cpu, 1) + "%" : "\u2014"
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: Commons.Util.alpha(root.foreground, 0.75)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                // Resident memory.
                Rectangle {
                  width: procColumn.memWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: Commons.Util.alpha(root.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(root.foreground, 0.12)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: procRow.modelData.memMb !== null ? strings.t("values.mb").arg(numbered(procRow.modelData.memMb, 0)) : "\u2014"
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: Commons.Util.alpha(root.foreground, 0.75)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                // The ports the process listens on.
                Rectangle {
                  width: procColumn.portWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: Commons.Util.alpha(root.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(root.foreground, 0.12)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: procRow.modelData.ports !== "" ? procRow.modelData.ports : "\u2014"
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    color: Commons.Util.alpha(root.foreground, 0.7)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                // Upload and download for this process.
                Rectangle {
                  width: procColumn.netWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: Commons.Util.alpha(root.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(root.foreground, 0.12)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: {
                      var up = procRow.modelData.netUpKb
                      var down = procRow.modelData.netDownKb
                      if (up === null || down === null || (up === 0 && down === 0)) return "\u2014"
                      return "\u2191 " + root.rateKb(up) + "  \u2193 " + root.rateKb(down)
                    }
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: Commons.Util.alpha(root.foreground, 0.75)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }
              }
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("proc.killHint")
            color: Commons.Util.alpha(root.foreground, 0.55)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }

        // ---------- Settings ----------
        Column {
          id: settingsColumn
          width: parent.width
          spacing: Style.space(8)
          visible: root.tab === 10

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("tab.settings")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("settings.refresh")
            color: Commons.Util.alpha(root.foreground, 0.6)
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Row {
            id: refreshRow
            width: parent.width
            spacing: Style.space(4)

            readonly property real cellWidth: (width - spacing * 4) / 5

            Repeater {
              model: [1, 2, 3, 5, 10]

              Button {
                required property var modelData
                width: refreshRow.cellWidth
                height: Style.spacing.controlHeight
                text: strings.t("settings.seconds").arg(modelData)
                fontSize: Style.font.caption
                foreground: root.foreground
                fontFamily: root.fontFamily
                bordered: true
                active: root.pollSeconds === modelData
                onClicked: root.saveSetting("refreshIntervalSec", modelData)
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("settings.figures")
            color: Commons.Util.alpha(root.foreground, 0.6)
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Row {
            id: figuresRow
            width: parent.width
            spacing: Style.space(4)

            readonly property real cellWidth: (width - spacing * 2) / 3

            Repeater {
              model: [
                { value: "both", label: strings.t("settings.figuresBoth") },
                { value: "usage", label: strings.t("settings.figuresUsage") },
                { value: "temperature", label: strings.t("settings.figuresTemp") }
              ]

              Button {
                required property var modelData
                width: figuresRow.cellWidth
                height: Style.spacing.controlHeight
                text: modelData.label
                fontSize: Style.font.caption
                foreground: root.foreground
                fontFamily: root.fontFamily
                bordered: true
                active: root.barFigures === modelData.value
                onClicked: root.saveSetting("barFigures", modelData.value)
              }
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("settings.bar")
            color: Commons.Util.alpha(root.foreground, 0.6)
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          ToggleRow {
            label: strings.t("settings.cpu")
            value: root.barCpu
            onToggled: root.saveSetting("barShowCpu", !root.barCpu)
          }

          ToggleRow {
            label: strings.t("settings.gpu")
            value: root.barGpu
            onToggled: root.saveSetting("barShowGpu", !root.barGpu)
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("settings.fanHelper")
            color: Commons.Util.alpha(root.foreground, 0.6)
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Row {
            width: parent.width
            spacing: Style.space(6)

            Button {
              width: parent.width
              height: Style.spacing.controlHeight
              visible: root.fan === null && root.ecFan
              text: strings.t("fan.install")
              fontSize: Style.font.bodySmall
              foreground: root.foreground
              fontFamily: root.fontFamily
              bordered: true
              onClicked: root.manageFanReader(false)
            }

            Button {
              width: parent.width
              height: Style.spacing.controlHeight
              visible: root.ecReader
              text: strings.t("fan.uninstall")
              fontSize: Style.font.bodySmall
              foreground: root.foreground
              fontFamily: root.fontFamily
              bordered: true
              onClicked: root.manageFanReader(true)
            }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("settings.hint")
            color: Commons.Util.alpha(root.foreground, 0.55)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }

        // ---------- Memory ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.tab === 3

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("panel.memory")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          CardBox {
            width: parent.width
            visible: root.memory !== null && root.memory.usage !== null

            Meter {
              visible: root.memory !== null && root.memory.usage !== null
              label: strings.t("panel.usage")
              value: root.memory && root.memory.usage !== null ? root.percent(root.memory.usage) : ""
              split: memoryText()
              fraction: fill(root.memory ? root.memory.usage : null, 100)
            }
          }

          CardBox {
            width: parent.width
            visible: root.memory !== null && root.memory.swapTotalGb !== null && root.memory.swapTotalGb > 0

            Meter {
              visible: root.memory !== null && root.memory.swapTotalGb !== null && root.memory.swapTotalGb > 0
              label: strings.t("memory.swap")
              value: strings.t("values.gbPair").arg(numbered(root.memory.swapUsedGb, 1)).arg(numbered(root.memory.swapTotalGb, 1))
              fraction: fill(root.memory ? root.memory.swapUsedGb : null, root.memory && root.memory.swapTotalGb ? root.memory.swapTotalGb : 1)
              fillColor: heatColor(root.memory ? root.memory.swapUsage : null, 60, 85)
            }
          }

          CardBox {
            width: parent.width
            visible: root.memory !== null && root.memory.cachedGb !== null

            StatRow {
              visible: root.memory !== null && root.memory.cachedGb !== null
              label: strings.t("memory.cached")
              value: strings.t("values.gb").arg(numbered(root.memory.cachedGb, 1))
            }
          }
        }
        }
      }
    }
  }

  // ------------------------------------------------------------ components

  // A switch row: label on the left, an On/Off button that reports its own
  // state from the bridge rather than toggling optimistically.
  component ToggleRow: Row {
    id: toggleRow
    property string label: ""
    property bool value: false
    signal toggled()

    width: parent ? parent.width : 0
    spacing: Style.space(8)

    Text {
      id: toggleLabel
      textFormat: Text.PlainText
      text: toggleRow.label
      color: Commons.Util.alpha(root.foreground, 0.75)
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      anchors.verticalCenter: parent.verticalCenter
    }

    // Spacer takes exactly what is left of the row after the label and the
    // switch, so the switch never spills past the card's right edge.
    Item {
      width: Math.max(0, toggleRow.width - toggleLabel.implicitWidth - toggleSwitch.width - toggleRow.spacing * 2)
      height: 1
    }

    Button {
      id: toggleSwitch
      width: Style.space(88)
      height: Style.spacing.controlHeight
      text: toggleRow.value ? strings.t("cc.on") : strings.t("cc.off")
      fontSize: Style.font.bodySmall
      foreground: root.foreground
      fontFamily: root.fontFamily
      bordered: true
      active: toggleRow.value
      onClicked: toggleRow.toggled()
    }
  }

  // Label on the left, reading on the right, sharing one line.
  component StatRow: Row {
    id: statRow
    property string label: ""
    property string value: ""
    // With valueParts set, each entry is [text, colour, bold] so the arrows can
    // carry the series colours; a plain string value keeps the old behaviour.
    property var valueParts: []

    width: parent ? parent.width : 0
    spacing: Style.space(8)

    Text {
      id: statLabel
      // A long label (a mount point, a drive name) is elided instead of pushing
      // the value off the card.
      width: Math.min(implicitWidth, Math.max(0, statRow.width
        - (statRow.valueParts.length > 0 ? statValue.width : statValuePlain.width)
        - statRow.spacing * 2))
      textFormat: Text.PlainText
      text: statRow.label
      elide: Text.ElideRight
      color: Commons.Util.alpha(root.foreground, 0.6)
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Item {
      // The spacer must measure whichever value widget is actually showing:
      // positioners skip invisible children, so measuring the hidden parts Row
      // here pushed plain values off the row's right edge and clipped them.
      width: Math.max(0, statRow.width - statLabel.width
        - (statRow.valueParts.length > 0 ? statValue.width : statValuePlain.width)
        - statRow.spacing * 2)
      height: 1
    }

    Row {
      id: statValue
      spacing: Style.space(3)
      // An invisible Row still lays out its children, so an empty parts list
      // would leave the plain value pushed off the row's right edge. Skip the
      // Row entirely when there are no parts.
      visible: statRow.valueParts.length > 0
      width: visible ? implicitWidth : 0

      Repeater {
        model: statRow.valueParts

        Text {
          required property var modelData
          textFormat: Text.PlainText
          text: modelData[0]
          // modelData[1] is a colour string; an empty entry means default.
          color: modelData.length > 1 && modelData[1] !== "" && modelData[1] !== undefined
            ? modelData[1] : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: modelData.length > 2 && modelData[2] === true
        }
      }
    }

    Text {
      id: statValuePlain
      visible: statRow.valueParts.length === 0
      textFormat: Text.PlainText
      text: statRow.value
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
  }

  // A labelled meter: the reading sits opposite the label, the bar underneath
  // fills to the fraction, and an optional split reading sits beside the value.
  // A small line chart for two series of samples (read/write, down/up). The
  // scale follows the peak in the window, floored so an idle machine is flat
  // rather than noise.
  component LineChart: Canvas {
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
      ctx.strokeStyle = Commons.Util.alpha(root.foreground, 0.12)
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.moveTo(0, height - 1)
      ctx.lineTo(width, height - 1)
      ctx.stroke()
      ctx.lineWidth = Math.max(1, Style.space(1))
      for (var k = 0; k < series.length; k++) {
        var points = series[k] || []
        if (points.length < 2) continue
        ctx.strokeStyle = colours[k] ? colours[k] : root.foreground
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

  // A rounded backdrop that groups one overview item into a visible block.
  // Children are laid out in a padded Column, so cards with a meter, a rate
  // row and a chart all size themselves from their own content.
  component CardBox: Rectangle {
    id: cardBox
    default property alias contents: cardContent.data
    readonly property real padding: Style.space(8)

    color: Commons.Util.alpha(root.foreground, 0.06)
    radius: Style.space(8)
    border.width: 1
    border.color: Commons.Util.alpha(root.foreground, 0.10)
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

  // A square tile: the label above the reading, the bar across the bottom.
  // Two of these side by side read as one row of paired figures.
  component TileCard: Rectangle {
    id: tile
    property string label: ""
    property string value: ""
    property real fraction: 0
    property color fillColor: root.foreground

    width: parent ? parent.width : 0
    height: Math.min(width, Style.space(92))
    radius: Style.space(8)
    color: Commons.Util.alpha(root.foreground, 0.06)
    border.width: 1
    border.color: Commons.Util.alpha(root.foreground, 0.10)

    Text {
      id: tileLabel
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.space(8)
      textFormat: Text.PlainText
      text: tile.label
      elide: Text.ElideRight
      color: Commons.Util.alpha(root.foreground, 0.6)
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Text {
      id: tileValue
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: tileLabel.bottom
      anchors.topMargin: Style.space(4)
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      textFormat: Text.PlainText
      text: tile.value
      elide: Text.ElideRight
      color: tile.fillColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
    }

    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.margins: Style.space(8)
      height: Style.space(5)
      radius: height / 2
      color: Commons.Util.alpha(root.foreground, 0.12)

      Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        radius: parent.radius
        color: tile.fillColor
        width: parent.width * Math.max(0, Math.min(1, tile.fraction))

        Behavior on width {
          NumberAnimation { duration: Style.duration(240); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }
        Behavior on color { ColorAnimation { duration: Style.duration(200) } }
      }
    }
  }

  component Meter: Item {
    id: meter
    property string label: ""
    property string value: ""
    property string split: ""
    property real fraction: 0
    property color fillColor: root.foreground

    width: parent ? parent.width : 0
    implicitHeight: meterLabel.implicitHeight + Style.space(5) + Style.space(5)

    Text {
      id: meterLabel
      textFormat: Text.PlainText
      text: meter.label
      color: Commons.Util.alpha(root.foreground, 0.6)
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Row {
      anchors.right: parent.right
      anchors.top: parent.top
      spacing: Style.space(6)

      Text {
        textFormat: Text.PlainText
        visible: meter.split !== ""
        text: meter.split
        color: Commons.Util.alpha(root.foreground, 0.6)
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Text {
        textFormat: Text.PlainText
        text: meter.value
        color: meter.fillColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true

        Behavior on color { ColorAnimation { duration: Style.duration(200) } }
      }
    }

    Rectangle {
      id: meterTrack
      anchors.left: parent.left
      anchors.right: parent.right
      y: meterLabel.implicitHeight + Style.space(5)
      height: Style.space(5)
      radius: height / 2
      color: Commons.Util.alpha(root.foreground, 0.12)

      Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        radius: parent.radius
        color: meter.fillColor
        width: parent.width * Math.max(0, Math.min(1, meter.fraction))

        Behavior on width {
          NumberAnimation { duration: Style.duration(240); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }
        Behavior on color { ColorAnimation { duration: Style.duration(200) } }
      }
    }
  }
}