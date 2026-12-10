import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "components"
import "pages"
import "lib"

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

  Format { id: formatLib }
  Readout { id: readoutLib }
  Ports { id: portsLib }
  Hardware { id: hardwareLib; panel: root }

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

  readonly property string scriptPath: decodePath(Qt.resolvedUrl("service/sysstat"))
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property bool vertical: bar ? bar.vertical : false

  readonly property int pollSeconds: Math.max(1, Math.round(Number(setting("refreshIntervalSec", 3))))
  // With the panel closed the bar only needs to keep its figures warm, so
  // the poll slows down (borrowed from Murali-lns/omarchy-task-manager's
  // detail-aware interval): opening the panel flips back to full speed.
  readonly property int pollInterval: pollSeconds * 1000 * (opened ? 1 : 2)

  // The probe groups sysstat knows how to leave out.
  readonly property var allProbeGroups: ["cpu", "gpu", "fan", "memory", "disk",
    "net", "battery", "display", "ec", "procs", "ports"]
  // What each page draws. 0 overview, 1 CPU, 2 GPU, 3 memory, 4 disk,
  // 5 network, 6 processes, 7 keyboard, 8 battery, 9 control center,
  // 10 settings (which draws only the fan reader's state), 11 ports.
  readonly property var tabProbeGroups: ({
    0: ["cpu", "gpu", "fan", "memory", "disk", "net", "battery"],
    1: ["cpu"],
    2: ["gpu", "ec"],
    3: ["memory"],
    4: ["disk"],
    5: ["net"],
    6: ["cpu", "procs"],
    7: ["ec"],
    8: ["battery", "ec"],
    9: ["ec", "display"],
    10: ["fan"],
    11: ["ports"]
  })
  // What the bar's readout actually shows, switch by switch. With every switch
  // off this is empty and a poll reads nothing at all.
  readonly property var barProbeGroups: {
    var groups = []
    if (root.barCpu || root.barCpuTemp) groups.push("cpu")
    if (root.barGpu || root.barGpuTemp) groups.push("gpu")
    if (root.barFan) groups.push("fan")
    if (root.barMemory) groups.push("memory")
    if (root.barNetwork) groups.push("net")
    return groups
  }
  readonly property var probeGroups: {
    var need = root.barProbeGroups.slice()
    if (!root.opened) return need
    var page = tabProbeGroups[root.tab]
    if (!page) return need
    for (var i = 0; i < page.length; i++)
      if (need.indexOf(page[i]) === -1) need.push(page[i])
    return need
  }
  readonly property string probeSkip: {
    var skip = []
    for (var i = 0; i < allProbeGroups.length; i++)
      if (probeGroups.indexOf(allProbeGroups[i]) === -1) skip.push(allProbeGroups[i])
    return skip.join(",")
  }

  // Usage and temperature have their own switches per component.
  readonly property bool barCpuTemp: setting("barShowCpuTemp", true) !== false
  readonly property bool barGpuTemp: setting("barShowGpuTemp", true) !== false

  readonly property var cpu: stats && stats.cpu ? stats.cpu : null
  readonly property var gpu: stats && stats.gpu ? stats.gpu : null
  readonly property var fan: stats && stats.fan ? stats.fan : null
  readonly property var fan2: stats && stats.fan2 ? stats.fan2 : null
  // The vendor control-center state from the root EC bridge, when it is run.
  readonly property var ecRaw: stats && stats.ec ? stats.ec : null
  // What the panel has just asked for, before the next poll confirms it: the
  // buttons flip at once instead of after a full sampling round.
  property var ecOverride: ({})
  readonly property var ec: {
    if (!ecRaw) return null
    if (Object.keys(ecOverride).length === 0) return ecRaw
    var merged = JSON.parse(JSON.stringify(ecRaw))
    for (var k in ecOverride) {
      if (k === "oc") {
        if (merged.oc && ecOverride.oc) {
          merged.oc = { core: ecOverride.oc.core !== undefined ? ecOverride.oc.core : merged.oc.core,
                        mem: ecOverride.oc.mem !== undefined ? ecOverride.oc.mem : merged.oc.mem }
        }
        continue
      }
      merged[k] = ecOverride[k]
    }
    return merged
  }
  readonly property var battery: stats && stats.battery ? stats.battery : null
  readonly property var lighting: root.ec && root.ec.lighting ? root.ec.lighting : null
  readonly property var lightZones: root.lighting ? root.lighting.zones.filter(function(zone) { return zone.zone !== 3 }) : []
  property int lightZone: 0

  // The Win-key lock has its own optimistic override because the bridge only
  // reports it after the command has been picked up.
  property int winlockOverride: -1
  readonly property int winlockState: winlockOverride >= 0
    ? winlockOverride
    : (root.lighting && root.lighting.winlock !== null ? root.lighting.winlock : 0)

  // The keyboard-light-always-on switch gets the same treatment: bridge state
  // can lag behind the click, so the panel keeps an override until confirmed.
  property int kbdledOverride: -1
  readonly property int kbdledState: kbdledOverride >= 0
    ? kbdledOverride
    : (root.lighting && root.lighting.kbdled !== null ? root.lighting.kbdled : 1)

  // The zone's effect / brightness / colour also get an optimistic override:
  // a set takes about a second to reach the published state file, and the
  // swatches must light up on the click, not after it. The override holds the
  // last clicked values per zone and clears as soon as the bridge reports
  // what was asked for.
  property var lightOverrides: ({})
  readonly property var lightCurrent: {
    var over = lightOverrides[lightZone]
    var base = null
    for (var i = 0; i < lightZones.length; i++)
      if (lightZones[i].zone === lightZone) base = lightZones[i]
    if (!base) return over !== undefined ? over : null
    if (over !== undefined) return over
    return base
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

  // The bar's glyphs carry a hint of their subject's colour: enough to tell
  // the groups apart at a glance, muted enough to sit in any theme.
  readonly property color cpuIconColour: Qt.rgba(0.42, 0.72, 0.98, 1)      // blue
  readonly property color gpuIconColour: Qt.rgba(0.64, 0.55, 0.94, 1)     // violet
  readonly property color fanIconColour: Qt.rgba(0.55, 0.78, 0.90, 1)     // ice blue
  readonly property color memoryIconColour: Qt.rgba(0.86, 0.69, 0.42, 1)  // sand
  readonly property color netDownColour: readColour
  readonly property color netUpColour: writeColour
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
    // The mode just picked wins until a sample reports the new temperature.
    if (displayModeOverride === "standard") return 0
    if (displayModeOverride === "eye") return 1
    if (displayModeOverride === "night") return 2
    var t = root.display && root.display.temperature !== null ? root.display.temperature : 0
    if (t === 0 || t >= 6000) return 0
    return t >= 4500 ? 1 : 2
  }
  readonly property bool ecWritable: !!(root.ec && root.ec.mode !== null)
  // The fan tachometer is in the EC and nothing could read it yet.
  readonly property bool ecFan: !!(stats && stats.ecFan === true)
  // The sudo-granted EC reader this plugin's installer puts in place.
  readonly property bool ecReader: !!(stats && stats.ecReader === true)
  readonly property string installerPath: decodePath(Qt.resolvedUrl("service/install-fan-reader"))
  readonly property string ecCommandPath: decodePath(Qt.resolvedUrl("service/ec-command"))
  readonly property string displayModePath: decodePath(Qt.resolvedUrl("service/display-mode"))
  readonly property string lightSetPath: decodePath(Qt.resolvedUrl("service/light-set"))
  readonly property string procKillPath: decodePath(Qt.resolvedUrl("service/proc-kill"))

  function setLight(effect, brightness, r, g, b) { return hardwareLib.setLight(effect, brightness, r, g, b) }

  function lightOff() { return hardwareLib.lightOff() }

  function lightOn() { return hardwareLib.lightOn() }

  function toggleLight() { return hardwareLib.toggleLight() }

  // The kill button runs the helper rather than sending a signal from QML: it
  // refuses PID 1, kernel threads and other users' processes, and escalates
  // SIGTERM to SIGKILL only if the process is still there.
  // End-task queue: a grouped row ends several processes at once, and the
  // helper busy with one target holds the rest; onExited pumps the queue.

  // Floating panel state: the popup can detach into a free window that
  // drags anywhere and pins above everything.
  property bool floating: false
  property bool pinned: false
  property real floatX: 120
  property real floatY: 120
  property real floatW: Style.space(704)
  property real floatH: Style.space(660)
  readonly property real cardMaxHeight: floating
    ? root.floatH - Style.space(44) : panel.availableCardHeight

  function detachFloating() { root.floating = true }
  function embedFloating() { root.floating = false }

  function runKill(entry) { return hardwareLib.runKill(entry) }

  function killProcess(pid, force) { return hardwareLib.killProcess(pid, force) }

  property string displayModeOverride: ""
  function setDisplayMode(mode) { return hardwareLib.setDisplayMode(mode) }

  function screenOff() { return hardwareLib.screenOff() }

  // Actions go to the root bridge as a file name in the user's inbox; nothing
  // here runs as root and there is no password prompt.
  function sendEcCommand(name) { return hardwareLib.sendEcCommand(name) }

  function setThermalMode(mode) { return hardwareLib.setThermalMode(mode) }

  function toggleFanFull() { return hardwareLib.toggleFanFull() }

  // The sockets the machine reports, with what is plugged into each.
  readonly property var ports: stats && Array.isArray(stats.ports) ? stats.ports : []

  // The sockets on the chassis, as the user sees them: three regions, each
  // with the ports that sit there. Linux cannot enumerate an empty socket or
  // a charge-only device, so the list is the user's own, and the panel fills
  // in the state it can see for each entry.
  readonly property var portMap: setting("portMap", ({}))
  readonly property var portRegions: ["left", "right", "rear"]

  function regionName(region) { return portsLib.regionName(root, strings, region) }

  function regionPorts(region) { return portsLib.regionPorts(root, strings, region) }

  // One region's rows: the entries with something on them keep their own
  // rows; the empty ones collapse into a single summary line, so a chassis
  // with many unused sockets does not fill the card with "not connected".
  // Each item is { entry, devices }.
  function regionRows(region) { return portsLib.regionRows(root, strings, region) }

  // Every socket the map names, so the list below can show the rest.
  readonly property var mappedSockets: {
    var names = {}
    for (var r in portMap) {
      for (var i = 0; i < portMap[r].length; i++) {
        var e = portMap[r][i]
        if (e && e.usb) names[e.usb] = true
      }
    }
    return names
  }

  // Every socket with something on it, from this sample.
  readonly property var connectedSockets: {
    var seen = {}
    for (var i = 0; i < ports.length; i++) {
      var p = ports[i]
      if (p.kind === "usb" && p.socket !== "") seen[p.socket] = true
    }
    var out = []
    for (var k in seen) out.push(k)
    out.sort()
    return out
  }

  // Connected sockets that are not in the map: a device in a port nobody has
  // recorded yet still shows, instead of vanishing from the page.
  readonly property var unmappedSockets: {
    var out = []
    for (var i = 0; i < connectedSockets.length; i++) {
      if (!mappedSockets[connectedSockets[i]]) out.push(connectedSockets[i])
    }
    return out
  }

  // The USB devices on a socket, from this sample.
  function socketDevices(socket) { return portsLib.socketDevices(root, strings, socket) }

  function portEntryConnected(entry) { return portsLib.portEntryConnected(root, strings, entry) }

  // The display line of a docked Type-C socket, shown under the USB devices
  // like any other attached device: the EDID model on the left, the
  // resolution mode on the right. Empty when nothing is driving it.
  function entryDisplayText(entry) { return portsLib.entryDisplayText(root, strings, entry) }

  function entryDisplayModel(entry) { return portsLib.entryDisplayModel(root, strings, entry) }

  // What the row says: the attached device when one is known, the port's own
  // state when the kernel reports it, and "empty" for a socket nothing can
  // report on.
  // The link speed of a USB device, in the form people write it.
  function speedText(mbps) { return portsLib.speedText(root, strings, mbps) }

  // What a device's line says: its name and, when the bus reports one, the
  // speed it runs at.
  function deviceText(device) { return portsLib.deviceText(root, strings, device) }

  // A name that is too long for the card is cut, so it does not run into
  // the value beside it.
  function fittedText(text, limit) { return portsLib.fittedText(root, strings, text, limit) }

  // The rate of a USB link, or the bus a PCI link runs on. USB devices only
  // show the speed here: the generation adds another field without helping
  // the user judge the connection.
  function busText(part) { return portsLib.busText(root, strings, part) }

  // The line of a socket in a region: the bus and its rate, and the device
  // that is on it. An empty socket says so.
  function socketText(entry) { return portsLib.socketText(root, strings, entry) }

  // Whether something is plugged into this socket, whatever it is.
  function portEntryHasDevice(entry) { return portsLib.portEntryHasDevice(root, strings, entry) }

  function portEntryText(entry) { return portsLib.portEntryText(root, strings, entry) }

  readonly property var memory: stats && stats.memory ? stats.memory : null

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // ------------------------------------------------------------ formatting

  function decodePath(url) { return formatLib.decodePath(url) }

  function percent(value) { return formatLib.percent(value) }

  function degree(value) { return formatLib.degree(value) }

  function celsius(value) { return formatLib.celsius(value) }

  function watts(value) { return formatLib.watts(value) }

  function megabytes(value) { return formatLib.megabytes(value) }

  function numbered(value, decimals) { return formatLib.numbered(value, decimals) }

  // A meter needs a 0..1 fill; a missing reading draws nothing.
  function fill(value, max) { return formatLib.fill(value, max) }

  // Hot fills go urgent, warm ones stay in the foreground: the same rule the
  // shell uses for its own meters, without inventing a second palette.
  function heatColor(value, warm, hot) { return formatLib.heatColor(value, warm, hot, root.urgent, root.foreground) }

  function loadText() { return readoutLib.loadText(root, strings) }

  // The filesystem row that lives on a drive: the largest one when the same
  // disk carries several (/ and /boot), so a drive can be named after itself.
  function mountForDrive(name) { return readoutLib.mountForDrive(root, strings, name) }

  function vramText() { return readoutLib.vramText(root, strings) }

  // "2240 转/分", plus the cooling mode when the source knows it.
  // Role-based fan label for the overview meters, matching the CPU page.
  function fanMeterLabel(f, isSecond) { return readoutLib.fanMeterLabel(root, strings, f, isSecond) }

  // Fan status word: appended after the label so the label reads like
  // "CPU 风扇 · 自动"; the meter value carries rpm over max and percent.
  function fanMeterMode(f) { return readoutLib.fanMeterMode(root, strings, f) }

  // Overview fan reading: current over maximum rpm, then the percentage.
  function fanMeterValue(f) { return readoutLib.fanMeterValue(root, strings, f) }

  // Latest 1-minute load from the rolling history.
  function load1() { return readoutLib.load1(root, strings) }

  // Battery reading: the state and charge beside the battery's own rate when
  // the pack is doing any work, either charging or discharging.
  function batteryPowerText(b) { return readoutLib.batteryPowerText(root, strings, b) }

  // Whole-machine power: while the pack is discharging its rate is already
  // the total the system draws from it; on the adapter, the CPU package plus
  // the GPU board is the reading we can guarantee.
  function systemPowerText() { return readoutLib.systemPowerText(root, strings) }

  function fanText(f) { return readoutLib.fanText(root, strings, f) }

  function effectLabel(effect) { return readoutLib.effectLabel(root, strings, effect) }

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

  function rateMb(value) { return readoutLib.rateMb(root, strings, value) }




  // A short rate for the bar, where a whole "1.2 MB/s" does not fit.
  function shortRate(kb) { return readoutLib.shortRate(root, strings, kb) }

  function rateKb(value) { return readoutLib.rateKb(root, strings, value) }

  // Disk rates arrive in MB/s: below one MB/s show KB, above a GB/s show GB.
  function rateMbAuto(value) { return readoutLib.rateMbAuto(root, strings, value) }

  // Down/up or read/write pair with coloured arrows: green for download or
  // read, amber for upload or write, matching the chart series colours. Each
  // part is [text, colourString, bold]; colours go through as strings because
  // color objects do not survive the Repeater model round-trip reliably.
  function ratePairParts(firstValue, secondValue, firstFn, secondFn) { return readoutLib.ratePairParts(root, strings, firstValue, secondValue, firstFn, secondFn) }

  function batteryStateText(state) { return readoutLib.batteryStateText(root, strings, state) }

  function memoryText() { return readoutLib.memoryText(root, strings) }

  // ---------------------------------------------------------------- mark

  readonly property bool cpuUsageShown: root.barCpu && root.cpu !== null && root.cpu.usage !== null
  readonly property bool cpuTempShown: root.barCpuTemp && root.cpu !== null && root.cpu.temp !== null
  readonly property bool gpuUsageShown: root.barGpu && root.gpu !== null && root.gpu.usage !== null
  readonly property bool gpuTempShown: root.barGpuTemp && root.gpu !== null && root.gpu.temp !== null
  // The two components can be switched off on their own from the settings page.
  readonly property bool barCpu: setting("barShowCpu", true) !== false
  readonly property bool barGpu: setting("barShowGpu", true) !== false
  readonly property bool barFan: setting("barShowFan", true) !== false
  readonly property bool barMemory: setting("barShowMemory", true) !== false
  readonly property bool barNetwork: setting("barShowNetwork", true) !== false
  readonly property bool cpuGroupShown: cpuUsageShown || cpuTempShown
  readonly property bool gpuGroupShown: gpuUsageShown || gpuTempShown
  readonly property bool fanShown: barFan && root.fan !== null && typeof root.fan.rpm === "number"
  readonly property bool memoryShown: barMemory && root.memory !== null && root.memory.usage !== null
  readonly property bool netShown: barNetwork && root.net !== null
    && (root.net.rxKb !== null || root.net.txKb !== null)
  readonly property bool markShown: cpuGroupShown || gpuGroupShown || fanShown || memoryShown || netShown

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

  // Every instance of this widget on every bar, so a command that lands on
  // one of them reaches the others as well: a second monitor's panel shows
  // the same page.
  function allInstances() {
    return bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : [root]
  }

  function setTabOnAll(index) {
    var items = allInstances()
    for (var i = 0; i < items.length; i++) {
      // The other instances' tab property is set directly: their setTab is
      // the IPC handler, not a method on the widget.
      if (items[i] && items[i] !== root) items[i].tab = index
    }
    root.tab = index
    if (root.tab === 7) root.sendEcCommand("light-refresh")
  }

  // Installing or removing the fan reader is a one-time admin action, so it
  // runs in a visible floating terminal where the password prompt belongs and
  // where the result is legible. The panel re-reads once it exits, and the
  // regular poll picks the new state up in the meantime.
  function manageFanReader(uninstall) { return hardwareLib.manageFanReader(uninstall) }







  // The args of a lighting click that arrived while the previous helper was
  // still running.

  // light-set only drops a request file into the bridge's inbox, so the
  // helper exits within milliseconds; a queue still keeps rapid clicks from
  // being swallowed while one is in flight.
  function sendLight(args) { return hardwareLib.sendLight(args) }

  // A command is picked up within ~0.2 s and republished at once, so read the
  // result a few times over the next second instead of waiting for one slow
  // tick: the buttons then flip almost as soon as the controller answers.
  function refreshBurst() { return hardwareLib.refreshBurst() }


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
    function setRefresh(seconds: string): string {
      var n = Math.max(1, Math.min(60, parseInt(seconds, 10) || 0))
      return String(root.saveSetting("refreshIntervalSec", n))
    }
    function setTab(index: string): string {
      root.setTabOnAll(Math.max(0, Math.min(11, parseInt(index, 10) || 0)))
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
    // Only the groups this page (plus the bar) draws. The interval is the
    // same in both states; only the probes differ.
    // A hung probe must never leave the Process running forever: the next
    // poll would wait behind it and the panel would look frozen.
    // The helper gets a cleared environment: it reads /proc and sysfs and
    // calls df/nvidia-smi by PATH, so nothing else is inherited (borrowed
    // from Murali-lns/omarchy-task-manager).
    clearEnvironment: true
    environment: ({
      "PATH": "/usr/bin:/bin",
      "XDG_RUNTIME_DIR": Quickshell.env("XDG_RUNTIME_DIR") || ""
    })
    command: root.probeSkip.length > 0
      ? ["timeout", "-k", "1", "3", root.scriptPath, "--skip", root.probeSkip]
      : ["timeout", "-k", "1", "3", root.scriptPath]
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

      // A fresh reading confirms or corrects what the buttons assumed. The
      // override stays until the bridge has actually applied the change, so a
      // sample taken before the 1.5 s bridge tick does not flip the button
      // back for one round.
      if (root.ecOverride && Object.keys(root.ecOverride).length > 0) {
        var fresh = parsed && parsed.ec ? parsed.ec : null
        var settled = true
        for (var k in root.ecOverride) {
          if (k === "oc") {
            var want = root.ecOverride.oc
            var got = fresh && fresh.oc ? fresh.oc : null
            if (got
              && (want.core === undefined || got.core === want.core)
              && (want.mem === undefined || got.mem === want.mem)) continue
            settled = false
            continue
          }
          if (fresh && fresh[k] === root.ecOverride[k]) continue
          settled = false
        }
        if (settled) root.ecOverride = {}
      }

      // Clear lighting switch overrides only when the bridge's own state
      // agrees with what the user asked for.
      var freshLighting = parsed && parsed.lighting ? parsed.lighting : null
      if (root.winlockOverride >= 0) {
        var freshWinlock = freshLighting ? freshLighting.winlock : null
        if (freshWinlock === root.winlockOverride)
          root.winlockOverride = -1
      }
      if (root.kbdledOverride >= 0) {
        var freshKbdled = freshLighting ? freshLighting.kbdled : null
        if (freshKbdled === root.kbdledOverride)
          root.kbdledOverride = -1
      }
      // Lighting overrides clear per zone, once the bridge reports the exact
      // values that were clicked.
      var freshZones = freshLighting ? freshLighting.zones : []
      for (var zoneKey in root.lightOverrides) {
        var wanted = root.lightOverrides[zoneKey]
        for (var zi = 0; zi < freshZones.length; zi++) {
          var fz = freshZones[zi]
          if (fz.zone === Number(zoneKey)
              && fz.effect === wanted.effect && fz.brightness === wanted.brightness
              && fz.r === wanted.r && fz.g === wanted.g && fz.b === wanted.b) {
            var next = Object.assign({}, root.lightOverrides)
            delete next[zoneKey]
            root.lightOverrides = next
            break
          }
        }
      }
      // The display override lives until its own process exits, which is when
      // hyprsunset has taken the new temperature.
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

  // Switching pages changes what the next poll collects, so read once right
  // away instead of leaving the new page empty for an interval.
  onTabChanged: if (root.opened) Qt.callLater(root.refresh)

  // Opening the panel is a request for the current picture, not the one the
  // bar last fetched. Deferred a turn so the command binding has already
  // switched back to the full scan (the bar polls run it with --light).
  onOpenedChanged: {
    if (opened) Qt.callLater(root.refresh)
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
    // The hover tip just names the control center; the panel carries the
    // live readings, not the tooltip.
    tooltipText: strings.t("panel.title")
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) root.refreshAll()
      else root.toggle()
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
        visible: root.cpuGroupShown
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
          visible: root.cpuUsageShown
          widest: "100%"
          text: root.cpuUsageShown ? root.percent(root.cpu.usage) : ""
          color: Model.level(root.cpu ? root.cpu.usage : null, 75, 90) >= 2 ? root.urgent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter

          Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
        }

        MarkSlot {
            panel: root
          visible: root.cpuTempShown
          widest: "100\u00B0"
          text: root.cpuTempShown ? root.degree(root.cpu.temp) : ""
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
        visible: root.gpuGroupShown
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
          visible: root.gpuUsageShown
          widest: "100%"
          text: root.gpuUsageShown ? root.percent(root.gpu.usage) : ""
          color: Model.level(root.gpu ? root.gpu.usage : null, 75, 90) >= 2 ? root.urgent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter

          Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
        }

        MarkSlot {
            panel: root
          visible: root.gpuTempShown
          widest: "100\u00B0"
          text: root.gpuTempShown ? root.degree(root.gpu.temp) : ""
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
        visible: root.fanShown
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
          text: root.fanShown ? numbered(root.fan.rpm, 0) : ""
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
        visible: root.memoryShown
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
          text: root.memoryShown ? root.percent(root.memory.usage) : ""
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
        visible: root.netShown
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
          text: root.netShown ? root.shortRate(root.net ? root.net.rxKb : null) : ""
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
          text: root.netShown ? root.shortRate(root.net ? root.net.txKb : null) : ""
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

  // --------------------------------------------------------------- panel

  Component {
    id: panelContent
    PanelContent {
      owner: root
      i18n: strings
    }
  }

  // ------------------------------------------------------------ components










  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened && !root.floating
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(root.tab === 6 || root.tab === 11 ? 680 : 560))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)
    content: panelContent
  }

  // Floating panel: the same content in a free window that drags anywhere
  // and can pin above everything, so the readouts stay on screen while
  // working in other applications.
  FloatingPanel {
    id: floatPanel
    panel: root
    i18n: strings
    content: panelContent
  }
}
