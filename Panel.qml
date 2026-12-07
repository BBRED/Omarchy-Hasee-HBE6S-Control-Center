import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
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
  // The same interval drives the bar and every panel page. What differs is
  // the set of probes: each page collects only the figures it draws.
  readonly property int pollInterval: pollSeconds * 1000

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
  readonly property string installerPath: decodePath(Qt.resolvedUrl("install-fan-reader"))
  readonly property string ecCommandPath: decodePath(Qt.resolvedUrl("ec-command"))
  readonly property string displayModePath: decodePath(Qt.resolvedUrl("display-mode"))
  readonly property string lightSetPath: decodePath(Qt.resolvedUrl("light-set"))
  readonly property string procKillPath: decodePath(Qt.resolvedUrl("proc-kill"))

  function setLight(effect, brightness, r, g, b) {
    var over = {}
    var cur = root.lightCurrent || {}
    over.effect = effect
    over.brightness = brightness
    over.r = r; over.g = g; over.b = b
    over.speed = typeof cur.speed === "number" ? cur.speed : 3
    over.zone = lightZone
    var next = Object.assign({}, lightOverrides)
    next[lightZone] = over
    lightOverrides = next
    sendLight(["bash", lightSetPath, String(lightZone), String(effect),
      String(brightness), String(r), String(g), String(b), "3"])
    root.refreshBurst()
  }

  function lightOff() {
    // The off click must flip the button at once, and the override must match
    // what the bridge will publish (brightness 0, colours kept) so it clears
    // on confirmation instead of sticking forever.
    var cur = root.lightCurrent || {}
    var over = {}
    over.effect = typeof cur.effect === "number" ? cur.effect : 0
    over.brightness = 0
    over.speed = typeof cur.speed === "number" ? cur.speed : 3
    over.orientation = typeof cur.orientation === "number" ? cur.orientation : 0
    over.r = typeof cur.r === "number" ? cur.r : 255
    over.g = typeof cur.g === "number" ? cur.g : 186
    over.b = typeof cur.b === "number" ? cur.b : 0
    over.zone = lightZone
    var next = Object.assign({}, lightOverrides)
    next[lightZone] = over
    lightOverrides = next
    sendLight(["bash", lightSetPath, "off", String(lightZone)])
    root.refreshBurst()
  }

  function lightOn() {
    var cur = root.lightCurrent || {}
    var effect = typeof cur.effect === "number" ? cur.effect : 0
    var brightness = typeof cur.brightness === "number" && cur.brightness > 0
      ? cur.brightness : 128
    var r = typeof cur.r === "number" ? cur.r : 255
    var g = typeof cur.g === "number" ? cur.g : 186
    var b = typeof cur.b === "number" ? cur.b : 0
    var over = {}
    over.effect = effect
    over.brightness = brightness
    over.speed = typeof cur.speed === "number" ? cur.speed : 3
    over.orientation = typeof cur.orientation === "number" ? cur.orientation : 0
    over.r = r
    over.g = g
    over.b = b
    over.zone = lightZone
    var next = Object.assign({}, lightOverrides)
    next[lightZone] = over
    lightOverrides = next
    sendLight(["bash", lightSetPath, String(root.lightZone), String(effect),
      String(brightness), String(r), String(g), String(b), "3"])
    root.refreshBurst()
  }

  function toggleLight() {
    if (root.lightCurrent && root.lightCurrent.brightness > 0)
      root.lightOff()
    else
      root.lightOn()
  }

  // The kill button runs the helper rather than sending a signal from QML: it
  // refuses PID 1, kernel threads and other users' processes, and escalates
  // SIGTERM to SIGKILL only if the process is still there.
  // End-task queue: a grouped row ends several processes at once, and the
  // helper busy with one target holds the rest; onExited pumps the queue.
  property var killQueue: []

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

  function runKill(entry) {
    killProc.command = entry.force
      ? ["bash", procKillPath, "--force", String(entry.pid)]
      : ["bash", procKillPath, String(entry.pid)]
    killProc.running = true
  }

  function killProcess(pid, force) {
    if (!pid || pid <= 1) return
    var entry = { pid: pid, force: force === true }
    if (killProc.running) { killQueue.push(entry); return }
    runKill(entry)
  }

  property string displayModeOverride: ""
  function setDisplayMode(mode) {
    displayModeOverride = mode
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
    ecOverride.mode = mode
    sendEcCommand("mode-" + mode)
  }

  function toggleFanFull() {
    if (!root.ec) return
    var turningOn = !root.ec.fanfull
    ecOverride.fanfull = turningOn
    sendEcCommand(turningOn ? "fanfull-on" : "fanfull-off")
  }

  // The sockets the machine reports, with what is plugged into each.
  readonly property var ports: stats && Array.isArray(stats.ports) ? stats.ports : []

  // The sockets on the chassis, as the user sees them: three regions, each
  // with the ports that sit there. Linux cannot enumerate an empty socket or
  // a charge-only device, so the list is the user's own, and the panel fills
  // in the state it can see for each entry.
  readonly property var portMap: setting("portMap", ({}))
  readonly property var portRegions: ["left", "right", "rear"]

  function regionName(region) {
    var _lang = strings.language
    if (region === "left") return strings.t("ports.left")
    if (region === "right") return strings.t("ports.right")
    return strings.t("ports.rear")
  }

  function regionPorts(region) {
    var list = portMap ? portMap[region] : null
    return Array.isArray(list) ? list : []
  }

  // One region's rows: the entries with something on them keep their own
  // rows; the empty ones collapse into a single summary line, so a chassis
  // with many unused sockets does not fill the card with "not connected".
  // Each item is { entry, devices }.
  function regionRows(region) {
    var list = root.regionPorts(region)
    var kept = []
    var emptyNames = []
    for (var i = 0; i < list.length; i++) {
      var e = list[i]
      var devices = e.usb && e.usb !== "" ? root.socketDevices(e.usb) : []
      if (devices.length > 0 || root.portEntryConnected(e))
        kept.push({ entry: e, devices: devices })
      else if ((e.label || "") !== "USB")
        // A bare "USB" entry adds nothing to the summary; it appears as its
        // own row the moment something is plugged into it.
        emptyNames.push(e.label || e.usb || e.display || e.ethernet || "")
    }
    return { kept: kept, emptyNames: emptyNames }
  }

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
  function socketDevices(socket) {
    var out = []
    if (socket === "") return out
    for (var i = 0; i < ports.length; i++) {
      var p = ports[i]
      if (p.kind === "usb" && p.socket === socket) out.push(p)
    }
    return out
  }

  function portEntryConnected(entry) {
    if (!entry) return false
    if (entry.headset) {
      for (var i = 0; i < ports.length; i++)
        if (ports[i].kind === "headset") return ports[i].state === "connected"
      return false
    }
    if (entry.usb && entry.usb !== "") return socketDevices(entry.usb).length > 0
    if (entry.display && entry.display !== "") {
      for (var i = 0; i < ports.length; i++)
        if (ports[i].kind === "display" && ports[i].name === entry.display)
          return ports[i].state === "connected"
      return false
    }
    if (entry.ethernet && entry.ethernet !== "") {
      for (var i = 0; i < ports.length; i++)
        if (ports[i].kind === "ethernet" && ports[i].name === entry.ethernet)
          return ports[i].state === "connected"
      return false
    }
    return false
  }

  // The display line of a docked Type-C socket, shown under the USB devices
  // like any other attached device: the EDID model on the left, the
  // resolution mode on the right. Empty when nothing is driving it.
  function entryDisplayText(entry) {
    if (!entry.display || entry.display === "") return ""
    for (var i = 0; i < ports.length; i++) {
      var p = ports[i]
      if (p.kind === "display" && p.name === entry.display) {
        if (p.state !== "connected") return ""
        return p.detail !== "" ? p.detail : strings.t("ports.plugged")
      }
    }
    return ""
  }

  function entryDisplayModel(entry) {
    if (!entry.display || entry.display === "") return ""
    for (var i = 0; i < ports.length; i++) {
      var p = ports[i]
      if (p.kind === "display" && p.name === entry.display && p.state === "connected")
        return p.model || ""
    }
    return ""
  }

  // What the row says: the attached device when one is known, the port's own
  // state when the kernel reports it, and "empty" for a socket nothing can
  // report on.
  // The link speed of a USB device, in the form people write it.
  function speedText(mbps) {
    var _lang = strings.language
    var v = parseFloat(mbps)
    if (!isFinite(v) || v <= 0) return ""
    if (v >= 1000) return strings.t("ports.speedGbps").arg(numbered(v / 1000, 1))
    return strings.t("ports.speedMbps").arg(numbered(v, v < 10 ? 1 : 0))
  }

  // What a device's line says: its name and, when the bus reports one, the
  // speed it runs at.
  function deviceText(device) {
    var speed = speedText(device.speed)
    if (speed === "") return device.name
    return device.name + " \u00b7 " + speed
  }

  // A name that is too long for the card is cut, so it does not run into
  // the value beside it.
  function fittedText(text, limit) {
    var t = String(text === null || text === undefined ? "" : text)
    return t.length > limit ? t.slice(0, Math.max(1, limit - 1)) + "\u2026" : t
  }

  // The rate of a USB link, or the bus a PCI link runs on. USB devices only
  // show the speed here: the generation adds another field without helping
  // the user judge the connection.
  function busText(part) {
    var bus = part.bus !== undefined ? part.bus : ""
    var raw = part.speed !== undefined && part.speed !== "" ? String(part.speed) : ""
    if (bus.indexOf("USB") === 0) return root.speedText(raw)
    var bits = []
    if (bus !== "") bits.push(bus)
    if (raw !== "") {
      // A USB link is measured in Mbps, a PCI one in GT/s.
      if (bus.indexOf("PCIe") === 0) bits.push(raw + " GT/s")
      else bits.push(root.speedText(raw))
    }
    return bits.join(" \u00b7 ")
  }

  // The line of a socket in a region: the bus and its rate, and the device
  // that is on it. An empty socket says so.
  function socketText(entry) {
    var _lang = strings.language
    var devices = entry.usb && entry.usb !== "" ? root.socketDevices(entry.usb) : []
    if (devices.length === 0) return strings.t("ports.empty")
    var bits = []
    for (var i = 0; i < devices.length; i++) {
      var bus = root.busText(devices[i])
      var name = root.fittedText(devices[i].name, 28)
      bits.push(bus !== "" ? bus + " \u00b7 " + name : name)
    }
    return bits.join(", ")
  }

  // Whether something is plugged into this socket, whatever it is.
  function portEntryHasDevice(entry) {
    if (!entry) return false
    if (entry.usb && entry.usb !== "") return socketDevices(entry.usb).length > 0
    return portEntryConnected(entry)
  }

  function portEntryText(entry) {
    var _lang = strings.language
    if (!entry) return ""
    if (entry.usb && entry.usb !== "") {
      var devices = socketDevices(entry.usb)
      if (devices.length === 0) return strings.t("ports.empty")
      var names = []
      for (var i = 0; i < devices.length; i++) names.push(devices[i].name)
      return names.join(", ")
    }
    if (entry.headset) {
      return portEntryConnected(entry) ? strings.t("ports.plugged") : strings.t("ports.empty")
    }
    if (entry.display && entry.display !== "") {
      // A display connector names the mode it runs in, which is worth more
      // than a plain "connected".
      for (var i = 0; i < ports.length; i++) {
        if (ports[i].kind !== "display" || ports[i].name !== entry.display) continue
        if (ports[i].state !== "connected") return strings.t("ports.empty")
        return ports[i].detail !== "" ? ports[i].detail : strings.t("ports.plugged")
      }
      return strings.t("ports.empty")
    }
    if (entry.ethernet && entry.ethernet !== "") {
      return portEntryConnected(entry) ? strings.t("ports.plugged") : strings.t("ports.empty")
    }
    // A socket with no source behind it: an empty one, or a charge-only
    // device, which the kernel never enumerates. The page says as much, so
    // the row states the visible fact.
    return strings.t("ports.empty")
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

  // A fixed-width slot for a bar figure: the text sits right-aligned inside a
  // box sized to the widest shape the slot can ever hold, measured once from
  // that shape itself. The mark then never changes width as a reading gains
  // or loses a digit.
  // One framed group on the bar: icon and figures together in a single small
  // box, like the shell's own tray chips. A fixed-width slot inside keeps the
  // box from breathing as a reading gains or loses a digit: the slot is sized
  // to the widest shape it can ever hold, measured once from that shape.
  component MarkBox: Rectangle {
    id: markBox
    // The caller lays out its glyph and values inside the row.
    default property alias content: contentRow.data
    width: contentRow.implicitWidth + Style.space(12)
    height: Style.space(20)
    radius: Style.space(4)
    color: Commons.Util.alpha(root.foreground, 0.05)
    border.width: 1
    border.color: Commons.Util.alpha(root.foreground, 0.14)
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined

    Row {
      id: contentRow
      anchors.centerIn: parent
      spacing: Style.space(4)
    }
  }

  // A fixed-width numeric slot for use inside a MarkBox: right-aligned,
  // sized to the widest shape the slot can ever hold, measured from it.
  component MarkSlot: Text {
    id: markSlot
    property string widest: ""
    width: Math.max(implicitWidth, widestProbe.implicitWidth)
    horizontalAlignment: Text.AlignRight
    textFormat: Text.PlainText

    Text {
      id: widestProbe
      visible: false
      textFormat: Text.PlainText
      font: markSlot.font
      text: markSlot.widest
    }
  }

  // The figure text style shared by every box.
  component MarkText: Text {
    textFormat: Text.PlainText
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    font.bold: true
    anchors.verticalCenter: parent.verticalCenter
  }

  // A short rate for the bar, where a whole "1.2 MB/s" does not fit.
  function shortRate(kb) {
    if (kb === null || kb === undefined) return ""
    if (kb >= 1048576) return numbered(kb / 1048576, 1) + "G"
    if (kb >= 1024) return numbered(kb / 1024, 1) + "M"
    return numbered(kb, 0) + "K"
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
    onExited: function(exitCode) {
      root.refreshBurst()
      if (root.killQueue.length > 0) root.runKill(root.killQueue.shift())
    }
  }

  Process {
    id: lightProc
    onExited: function(exitCode) {
      root.refreshBurst()
      // A click that arrived while this one was still going is queued, not
      // dropped: the last request runs the moment the helper exits.
      if (root.pendingLight !== null) {
        var args = root.pendingLight
        root.pendingLight = null
        lightProc.command = args
        lightProc.running = true
      }
    }
  }

  // The args of a lighting click that arrived while the previous helper was
  // still running.
  property var pendingLight: null

  // light-set only drops a request file into the bridge's inbox, so the
  // helper exits within milliseconds; a queue still keeps rapid clicks from
  // being swallowed while one is in flight.
  function sendLight(args) {
    if (lightProc.running) { pendingLight = args; return }
    lightProc.command = args
    lightProc.running = true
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
    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      // While the process search box holds focus its keys are text, not
      // panel shortcuts: typing "j" must not scroll the list.
      blocked: procSearch.activeFocus
      // The card is capped to what the screen can show; the rest scrolls, so a
      // section at the bottom is never simply unreachable.
      readonly property real fullHeight: column.implicitHeight
      implicitHeight: Math.min(fullHeight, Math.max(Style.space(320), root.cardMaxHeight - Style.space(24)))

      // j/k and the arrow keys scroll the open page. The process table scrolls
      // inside its own list; every other page scrolls the card itself.
      function scrollRows(delta) {
        if (root.tab === 6) {
          procList.contentY = Math.max(0,
            Math.min(procList.contentHeight - procList.height, procList.contentY + delta))
        } else {
          flick.contentY = Math.max(0,
            Math.min(flick.contentHeight - flick.height, flick.contentY + delta))
        }
      }

      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) {
        if (dy !== 0) scrollRows(dy * Style.space(48))
      }
      onTextKey: function(text, modifiers) {
        if (text === "r" || text === "R") root.refreshAll()
        if (text === "j") scrollRows(Style.space(48))
        if (text === "k") scrollRows(-Style.space(48))
      }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        // A click anywhere outside a text input hands the keys back to the
        // panel, so the search box drops its highlight and caret. The tap
        // handler coexists with flicking; the input itself eats its own
        // clicks, so focusing the box never goes through here.
        TapHandler {
          onTapped: keyCatcher.forceActiveFocus()
        }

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

            // Detach into a floating window: draggable, pinnable.
            Text {
              width: parent.width
              horizontalAlignment: Text.AlignRight
              textFormat: Text.PlainText
              text: strings.t("panel.float")
              color: Commons.Color.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.detachFloating()
              }
            }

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
              { id: 10, label: strings.t("tab.settings") },
              { id: 11, label: strings.t("tab.ports") }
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
                root.setTabOnAll(modelData.id)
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
                  + (driveBlock.modelData.tempC !== null && driveBlock.modelData.tempC !== undefined
                    ? " \u00b7 " + root.celsius(driveBlock.modelData.tempC) : "")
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

          // Temperature and frequency sit side by side as the first row,
          // right under the section title; when either card is missing its
          // partner takes the full width.
          Row {
            width: parent.width
            spacing: Style.space(6)

            readonly property real cellWidth: (width - spacing) / 2

            CardBox {
              width: visible
                ? (root.cpu !== null && root.cpu.temp !== null ? parent.cellWidth : parent.width)
                : 0
              visible: root.cpu !== null && root.cpu.temp !== null

              Meter {
                label: strings.t("panel.temperature")
                value: root.cpu && root.cpu.temp !== null ? root.celsius(root.cpu.temp) : ""
                fraction: fill(root.cpu ? root.cpu.temp : null, 100)
                fillColor: heatColor(root.cpu ? root.cpu.temp : null, 80, 90)
              }
            }

            CardBox {
              width: visible
                ? (root.cpu !== null && root.cpu.freqCur !== null ? parent.cellWidth : parent.width)
                : 0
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

          // The four meter cards sit two to a row: usage / frequency, then
          // temperature / vram. When one card of a pair is missing its
          // partner takes the full width instead of leaving a half-row gap.
          Row {
            width: parent.width
            spacing: Style.space(6)

            readonly property real cellWidth: (width - spacing) / 2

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
              width: visible
                ? (root.gpu !== null && root.gpu.usage !== null ? parent.cellWidth : parent.width)
                : 0
              visible: root.gpu !== null && root.gpu.freqCur !== null

              Meter {
                label: strings.t("panel.frequency")
                value: root.gpu && root.gpu.freqCur !== null
                  ? numbered(root.gpu.freqCur, 0)
                    + (root.gpu.freqMax !== null ? " / " + numbered(root.gpu.freqMax, 0) : "") + " MHz"
                  : ""
                fraction: fill(root.gpu ? root.gpu.freqCur : null, root.gpu && root.gpu.freqMax !== null ? root.gpu.freqMax : 1)
              }
            }
          }

          Row {
            width: parent.width
            spacing: Style.space(6)

            readonly property real cellWidth: (width - spacing) / 2

            CardBox {
              width: visible
                ? (root.gpu !== null && root.gpu.temp !== null ? parent.cellWidth : parent.width)
                : 0
              visible: root.gpu !== null && root.gpu.temp !== null

              Meter {
                label: strings.t("panel.temperature")
                value: root.gpu && root.gpu.temp !== null ? root.celsius(root.gpu.temp) : ""
                fraction: fill(root.gpu ? root.gpu.temp : null, 100)
                fillColor: heatColor(root.gpu ? root.gpu.temp : null, 80, 90)
              }
            }

            CardBox {
              width: visible
                ? (root.gpu !== null && root.gpu.temp !== null ? parent.cellWidth : parent.width)
                : 0
              visible: root.gpu !== null && root.gpu.vramTotal !== null

              Meter {
                label: strings.t("panel.vram")
                value: vramText()
                fraction: root.gpu && root.gpu.vramUsed !== null && root.gpu.vramTotal
                  ? fill(root.gpu.vramUsed, root.gpu.vramTotal) : 0
              }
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

          PanelSectionHeader {
            text: strings.t("cc.title")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          GroupBox {
            width: parent.width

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

          }
        }

        // The GPU's overclock switch sits in its own box, under the GPU's
        // name: it is a different component's control, not another mode of
        // the thermal one. The "Graphics" heading stays outside the box, as
        // a section title like the other pages use.
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.tab === 9 && root.ec && root.ec.oc !== null

          PanelSectionHeader {
            text: strings.t("panel.gpu")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          GroupBox {
            width: parent.width

            ToggleRow {
              id: ocToggle
              label: strings.t("cc.oc")
              helpText: strings.t("cc.ocHint")
              value: !!root.ec && root.ec.oc !== null && root.ec.oc.core > 0
              onToggled: {
                var turningOn = !(root.ec && root.ec.oc && root.ec.oc.core > 0)
                ecOverride.oc = { core: turningOn ? 100 : 0, mem: turningOn ? 400 : 0 }
                root.sendEcCommand(turningOn ? "oc-on" : "oc-off")
              }
            }
          }
        }

        // ---------- Display ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.tab === 9

          PanelSectionHeader {
            text: strings.t("display.title")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          GroupBox {
            width: parent.width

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
                  + (diskDriveBlock.modelData.tempC !== null && diskDriveBlock.modelData.tempC !== undefined
                    ? " \u00b7 " + root.celsius(diskDriveBlock.modelData.tempC) : "")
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

          GroupBox {
            width: parent.width

            Row {
              id: zoneRow
              width: parent.width
              spacing: Style.space(6)
              visible: root.lightZones.length > 0

              Repeater {
                model: root.lightZones
                Button {
                  required property var modelData
                  height: Style.spacing.controlHeight
                  text: modelData.zone === 0 ? strings.t("light.zone0")
                    : modelData.zone === 1 ? strings.t("light.zone1") : strings.t("light.zone2")
                  fontSize: Style.font.caption
                  foreground: root.foreground
                  fontFamily: root.fontFamily
                  width: (zoneRow.width - zoneRow.spacing * 2) / 3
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

              readonly property real cellWidth: (width - spacing * 5) / 6

              Repeater {
                model: [
                  { r: 255, g: 255, b: 255 },
                  { r: 255, g: 45, b: 45 },
                  { r: 34, g: 197, b: 94 },
                  { r: 59, g: 130, b: 246 },
                  { r: 255, g: 186, b: 0 },
                  { r: 168, g: 85, b: 247 }
                ]
                Rectangle {
                  id: colourButton
                  required property var modelData
                  // A plain colour tile instead of the kit Button: the kit
                  // paints a grey hover fill that washes the swatch out, and
                  // the old black selection ring fought the colour. Selection
                  // is now a 3 px ring in the theme foreground, and hover
                  // only thins the outline, so the colour never changes.
                  readonly property bool chosen: root.lightCurrent !== null
                    && root.lightCurrent.r === modelData.r
                    && root.lightCurrent.g === modelData.g
                    && root.lightCurrent.b === modelData.b
                  width: colourRow.cellWidth
                  height: Style.spacing.controlHeight
                  radius: Style.cornerRadius
                  color: Qt.rgba(modelData.r / 255, modelData.g / 255,
                                 modelData.b / 255, 1)
                  border.width: chosen ? 3 : (hover.containsMouse ? 2 : 0)
                  border.color: root.foreground
                  Behavior on border.width {
                    NumberAnimation { duration: Style.duration(120) }
                  }

                  MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.setLight(
                      root.lightCurrent ? root.lightCurrent.effect : 0,
                      root.lightCurrent ? root.lightCurrent.brightness : 128,
                      colourButton.modelData.r, colourButton.modelData.g,
                      colourButton.modelData.b)
                  }
                }
              }
            }

            Button {
              width: parent.width
              height: Style.spacing.controlHeight
              text: root.lightCurrent && root.lightCurrent.brightness > 0
                ? strings.t("light.off") : strings.t("light.on")
              fontSize: Style.font.caption
              foreground: root.foreground
              fontFamily: root.fontFamily
              bordered: true
              onClicked: root.toggleLight()
            }

            ToggleRow {
              label: strings.t("light.kbdled")
              value: root.kbdledState === 1
              helpText: strings.t("light.kbdledHint")
              onToggled: {
                var turningOn = root.kbdledState !== 1
                root.kbdledOverride = turningOn ? 1 : 0
                root.sendEcCommand(turningOn ? "kbdled-on" : "kbdled-off")
              }
            }

            ToggleRow {
              glyph: "\uf17a"   // the Windows key
              label: "键"
              onText: strings.t("light.winlockOn")
              offText: strings.t("light.winlockOff")
              value: root.winlockState === 1
              onToggled: {
                var turningOn = root.winlockState !== 1
                root.winlockOverride = turningOn ? 1 : 0
                root.sendEcCommand(turningOn ? "winlock-on" : "winlock-off")
              }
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

        
          }
        }

        // ---------- Processes ----------
        Column {
          id: procColumn
          width: parent.width
          spacing: Style.space(6)
          visible: root.tab === 6

          // What the search box is filtering by right now.
          property string procQuery: ""

          // No auto-focus: the search box lights up only once it actually
          // holds focus (a click, or Tab into it). Until then the panel's
          // j/k/r shortcuts keep working. Leaving the page hands the focus
          // back to the key catcher.
          onVisibleChanged: {
            if (!visible) Qt.callLater(function() { keyCatcher.forceActiveFocus() })
          }

          // The column widths of the table, shared by the header and the rows:
          // name, CPU, GPU, memory, ports, download, upload, then the kill
          // button. The process page widens the card to fit them.
          readonly property real nameWidth: Style.space(84)
          readonly property real cpuWidth: Style.space(56)
          readonly property real gpuWidth: Style.space(56)
          readonly property real memWidth: Style.space(68)
          readonly property real portWidth: Style.space(120)
          readonly property real downWidth: Style.space(80)
          readonly property real upWidth: Style.space(80)
          readonly property real killWidth: Style.space(56)

          // The rows scroll inside their own ListView with a scrollbar, so
          // the page stays about as tall as the overview instead of filling
          // the screen.
          readonly property real rowHeight: Style.space(22)
          readonly property real listMaxHeight: Style.space(260)

          // How the rows are ordered: a column key, then a direction. The
          // same header sorts again the other way on a second click. The
          // process page opens sorted by name.
          property string sortKey: "name"
          property bool sortAsc: true

          readonly property var sorters: ({
            name: function(p) { return p.name.toLowerCase() },
            cpu: function(p) { return p.cpu === null ? -1 : p.cpu },
            gpu: function(p) { return p.gpu === null ? -1 : p.gpu },
            mem: function(p) { return p.memMb === null ? -1 : p.memMb },
            ports: function(p) { return p.ports !== "" ? 1 : 0 },
            down: function(p) { return p.netDownKb === null ? -1 : p.netDownKb },
            up: function(p) { return p.netUpKb === null ? -1 : p.netUpKb }
          })

          readonly property var sortedProcs: {
            var rows = root.procs.slice()
            // Name, PID and listening port all match the same query, so
            // "chrome", a bare PID and a port number are one search box.
            var query = procQuery.trim().toLowerCase()
            if (query !== "") {
              rows = rows.filter(function(p) {
                return p.name.toLowerCase().indexOf(query) !== -1
                  || String(p.pid).indexOf(query) !== -1
                  || String(p.ports).toLowerCase().indexOf(query) !== -1
              })
            }
            var fn = sorters[sortKey]
            if (fn) {
              rows.sort(function(a, b) {
                var x = fn(a), y = fn(b)
                if (x === y) return 0
                var r = x < y ? -1 : 1
                return sortAsc ? r : -r
              })
            }
            return rows
          }

          // Grouped view and selection, modelled after
          // Murali-lns/omarchy-task-manager: same-name processes collapse
          // into one expandable row whose figures are the sums of the group,
          // rows are selected by click, and the end-task actions live in a
          // footer instead of on every row.
          property bool grouped: false
          property var expanded: ({})
          property string selectedKey: ""
          property string armedKey: ""

          readonly property bool selectedAlive: {
            if (selectedKey === "") return false
            for (var i = 0; i < displayRows.length; i++)
              if (displayRows[i].key === selectedKey) return true
            return false
          }

          readonly property var displayRows: {
            var rows = sortedProcs
            var out = []
            if (!grouped) {
              for (var i = 0; i < rows.length; i++) {
                var p = rows[i]
                out.push({ key: "p" + p.pid, isGroup: false, count: 1, pid: p.pid,
                  name: p.name, cpu: p.cpu, gpu: p.gpu, memMb: p.memMb,
                  ports: p.ports, netUpKb: p.netUpKb, netDownKb: p.netDownKb })
              }
              return out
            }
            var order = []
            var groups = {}
            for (var j = 0; j < rows.length; j++) {
              var q = rows[j]
              var g = groups[q.name]
              if (!g) {
                g = groups[q.name] = { key: "g:" + q.name, isGroup: true, count: 0,
                  pid: -1, name: q.name, cpu: null, gpu: null, memMb: null,
                  ports: [], netUpKb: null, netDownKb: null }
                order.push(g)
              }
              g.count += 1
              if (q.cpu !== null) g.cpu = (g.cpu === null ? 0 : g.cpu) + q.cpu
              if (q.gpu !== null) g.gpu = (g.gpu === null ? 0 : g.gpu) + q.gpu
              if (q.memMb !== null) g.memMb = (g.memMb === null ? 0 : g.memMb) + q.memMb
              if (q.netUpKb !== null) g.netUpKb = (g.netUpKb === null ? 0 : g.netUpKb) + q.netUpKb
              if (q.netDownKb !== null) g.netDownKb = (g.netDownKb === null ? 0 : g.netDownKb) + q.netDownKb
              if (q.ports !== "") {
                var parts = q.ports.split(" ")
                for (var s = 0; s < parts.length; s++)
                  if (parts[s] !== "" && g.ports.indexOf(parts[s]) === -1) g.ports.push(parts[s])
              }
            }
            for (var k = 0; k < order.length; k++) {
              var grp = order[k]
              grp.ports = grp.ports.join(" ")
              out.push(grp)
              if (expanded[grp.name]) {
                for (var m = 0; m < rows.length; m++) {
                  var c = rows[m]
                  if (c.name !== grp.name) continue
                  out.push({ key: "p" + c.pid, isGroup: false, count: 1, pid: c.pid,
                    name: c.name, cpu: c.cpu, gpu: c.gpu, memMb: c.memMb,
                    ports: c.ports, netUpKb: c.netUpKb, netDownKb: c.netDownKb })
                }
              }
            }
            return out
          }

          function toggleGroup(name) {
            var next = {}
            for (var k in expanded) next[k] = expanded[k]
            next[name] = !next[name]
            expanded = next
          }

          function endSelected(force) {
            var row = null
            for (var i = 0; i < displayRows.length; i++)
              if (displayRows[i].key === selectedKey) { row = displayRows[i]; break }
            if (!row) return
            if (row.isGroup) {
              for (var n = 0; n < procs.length; n++)
                if (procs[n].name === row.name) killProcess(procs[n].pid, force)
            } else {
              killProcess(row.pid, force)
            }
            if (!force) armedKey = selectedKey
          }

          function selectedName() {
            for (var i = 0; i < displayRows.length; i++)
              if (displayRows[i].key === selectedKey)
                return displayRows[i].isGroup
                  ? displayRows[i].name + "（" + displayRows[i].count + "）"
                  : displayRows[i].name + "（PID " + displayRows[i].pid + "）"
            return ""
          }

          // The rows live in a ListModel and are updated in place. Replacing
          // a JS array every poll would rebuild every delegate and yank the
          // list back to the top in the middle of a scroll.
          ListModel { id: procModel }

          function rowFields(p) {
            // ListModel drops a null member and never creates a role for it,
            // which would leave the delegate's required properties unbound.
            // Every numeric field is >= 0 when read, so -1 marks "no reading".
            return {
              key: p.key, isGroup: p.isGroup, count: p.count,
              pid: p.pid, name: p.name,
              cpu: p.cpu === null ? -1 : p.cpu,
              gpu: p.gpu === null ? -1 : p.gpu,
              memMb: p.memMb === null ? -1 : p.memMb,
              ports: p.ports,
              netUpKb: p.netUpKb === null ? -1 : p.netUpKb,
              netDownKb: p.netDownKb === null ? -1 : p.netDownKb
            }
          }

          function syncProcModel() {
            var rows = sortedProcs
            // Whether the view is parked at the end, read before the model
            // changes: layout after the change nudges contentY, which would
            // otherwise look like the user scrolled away from the bottom.
            var wasAtBottom = procList && procList.height > 0 &&
              procList.contentY >= procList.contentHeight - procList.height - 2
            // Empty cache (first sample, or a fully replaced list): plain fill.
            if (procModel.count === 0) {
              for (var a = 0; a < rows.length; a++) procModel.append(rowFields(rows[a]))
              return
            }
            // Drop the rows whose process has gone.
            var wanted = {}
            for (var i = 0; i < rows.length; i++) wanted[rows[i].key] = true
            for (var r = procModel.count - 1; r >= 0; r--) {
              if (!wanted[procModel.get(r).key]) procModel.remove(r)
            }
            // Then walk the target order: move a row into place, insert a new
            // one, or update the figures of the row already there. None of
            // these rebuilds a delegate, which is what made the table blink
            // whenever a process started or stopped.
            var at = {}
            for (var j = 0; j < procModel.count; j++) at[procModel.get(j).key] = j
            for (var pos = 0; pos < rows.length; pos++) {
              var row = rows[pos]
              var cur = at[row.key]
              if (cur === undefined) {
                procModel.insert(pos, rowFields(row))
                for (var k1 in at) if (at[k1] >= pos) at[k1] += 1
                at[row.key] = pos
              } else if (cur !== pos) {
                procModel.move(cur, pos, 1)
                if (cur < pos) {
                  for (var k2 in at) if (at[k2] > cur && at[k2] <= pos) at[k2] -= 1
                } else {
                  for (var k3 in at) if (at[k3] >= pos && at[k3] < cur) at[k3] += 1
                }
                at[row.key] = pos
              }
              procModel.set(pos, rowFields(row))
            }
            // Keep a selection that points at a live row: the first one when
            // nothing is selected, and the top row when the selection left.
            if (rows.length > 0) {
              var ok = false
              for (var w = 0; w < rows.length; w++)
                if (rows[w].key === selectedKey) { ok = true; break }
              if (!ok) selectedKey = rows[0].key
            } else selectedKey = ""
            // A shorter list (processes exiting) can leave contentY past the
            // new end, which draws a blank page under a bar that no longer
            // matches; a longer one must keep a view that was at the bottom
            // at the bottom. Fix both once the layout settles.
            Qt.callLater(function() {
              if (!procList) return
              var maxY = Math.max(0, procList.contentHeight - procList.height)
              if (procList.contentY > maxY || wasAtBottom) procList.contentY = maxY
            })
          }

          onSortedProcsChanged: syncProcModel()
          onDisplayRowsChanged: syncProcModel()
          Component.onCompleted: syncProcModel()

          function headerClicked(key) {
            if (key === "kill") return  // the action column does not sort
            if (sortKey === key) sortAsc = !sortAsc
            else { sortKey = key; sortAsc = key === "name" }
          }

          PanelSeparator { id: procSep; foreground: root.foreground }

          PanelSectionHeader {
            id: procHeader
            text: strings.t("proc.title")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          // Search box at the top of the page: filters by name, PID or
          // listening port as you type. FilterInput is a TextInput, so input
          // methods (fcitx5) work here too.
          Rectangle {
            id: procSearchBox
            width: parent.width
            height: Style.space(26)
            radius: Style.space(4)
            color: Commons.Util.alpha(root.foreground, procSearch.activeFocus ? 0.10 : 0.05)
            // Focus is loud on purpose: an accent border two pixels wide and
            // a brighter fill make it obvious the next keystrokes go here.
            border.width: procSearch.activeFocus ? 2 : 1
            border.color: procSearch.activeFocus
              ? Commons.Color.accent
              : Commons.Util.alpha(root.foreground, 0.16)

            Behavior on border.color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

            // The whole frame focuses the input, not just the text run: this
            // sits under the input, which keeps its own clicks.
            MouseArea {
              anchors.fill: parent
              onClicked: procSearch.forceActiveFocus()
            }

            Text {
              id: procSearchGlyph
              anchors.left: parent.left
              anchors.leftMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "\uf002"
              color: procSearch.activeFocus ? Commons.Color.accent : Commons.Util.alpha(root.foreground, 0.55)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }

            FilterInput {
              id: procSearch
              focus: false
              anchors.left: procSearchGlyph.right
              anchors.leftMargin: Style.space(6)
              anchors.right: parent.right
              anchors.rightMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              onTextChanged: procColumn.procQuery = text
              // Escape or Enter hands the keys back to the panel, so j/k
              // scroll again and a second Escape closes the card as usual.
              Keys.onEscapePressed: function(event) {
                keyCatcher.forceActiveFocus()
                event.accepted = true
              }
              Keys.onReturnPressed: function(event) {
                keyCatcher.forceActiveFocus()
                event.accepted = true
              }
              Keys.onEnterPressed: function(event) {
                keyCatcher.forceActiveFocus()
                event.accepted = true
              }
            }

            Text {
              anchors.fill: procSearch
              verticalAlignment: Text.AlignVCenter
              visible: procSearch.text.length === 0 && !procSearch.preeditText
              textFormat: Text.PlainText
              text: strings.t("proc.search")
              color: Commons.Util.alpha(root.foreground, 0.45)
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }
          }

          Text {
            id: procEmptyText
            width: parent.width
            visible: procColumn.sortedProcs.length === 0
            textFormat: Text.PlainText
            text: root.procs.length === 0 ? strings.t("proc.empty") : strings.t("proc.noMatches")
            color: Commons.Util.alpha(root.foreground, 0.6)
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }
          // The header: one cell per column, a click sorts by that column.
          Row {
            id: procHeaderRow
            width: parent.width - Style.space(10)
            spacing: Style.space(2)
            visible: procColumn.sortedProcs.length > 0

            Repeater {
              model: [
                { key: "name", label: strings.t("proc.colName"), width: procColumn.nameWidth, align: Text.AlignLeft },
                { key: "cpu", label: strings.t("proc.colCpu"), width: procColumn.cpuWidth, align: Text.AlignRight },
                { key: "gpu", label: strings.t("proc.colGpu"), width: procColumn.gpuWidth, align: Text.AlignRight },
                { key: "mem", label: strings.t("proc.colMem"), width: procColumn.memWidth, align: Text.AlignRight },
                { key: "ports", label: strings.t("proc.colPorts"), width: procColumn.portWidth, align: Text.AlignLeft },
                { key: "down", label: strings.t("proc.colDown"), width: procColumn.downWidth, align: Text.AlignRight },
                { key: "up", label: strings.t("proc.colUp"), width: procColumn.upWidth, align: Text.AlignRight }
              ]

                Rectangle {
                  id: headerCell
                  required property var modelData
                  width: modelData.width
                  height: Style.space(18)
                  radius: Style.space(4)
                  color: procColumn.sortKey === modelData.key
                    ? Commons.Util.alpha(root.foreground, 0.18)
                    : Commons.Util.alpha(root.foreground, 0.10)
                  border.width: 1
                  border.color: Commons.Util.alpha(root.foreground, 0.16)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: headerCell.modelData.label
                      + (procColumn.sortKey === headerCell.modelData.key
                        ? (procColumn.sortAsc ? " \u2191" : " \u2193") : "")
                    horizontalAlignment: headerCell.modelData.align
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    color: procColumn.sortKey === headerCell.modelData.key
                      ? root.foreground
                      : Commons.Util.alpha(root.foreground, 0.65)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                      keyCatcher.forceActiveFocus()
                      procColumn.headerClicked(headerCell.modelData.key)
                    }
                  }
                }
              }
            }

          // One row per process. A ListView, not a Repeater: the full process
          // table is hundreds of rows and only the visible ones are built.
          // The scrollbar is drawn here rather than as a control: the default
          // ScrollBar style draws nothing legible on the dark card.
          Item {
            id: procArea
            width: parent.width
            visible: procModel.count > 0
            readonly property real footerHeight: Style.space(30)
            height: Math.min(procModel.count * (procColumn.rowHeight + Style.space(2)),
              procColumn.listMaxHeight) + footerHeight

            ListView {
              id: procList
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              anchors.bottomMargin: parent.footerHeight
              anchors.rightMargin: Style.space(10)
              clip: true
              spacing: Style.space(2)
              boundsBehavior: Flickable.StopAtBounds
              interactive: contentHeight > height
              // Updated in place by syncProcModel(), never swapped out, so a
              // poll cannot reset the scroll position.
              model: procModel

              // The list owns its presses for flicking, so the parent's tap
              // handler never sees a click on a row; take focus back here.
              TapHandler {
                onTapped: keyCatcher.forceActiveFocus()
              }

              delegate: Item {
              id: procRow
              required property string key
              required property bool isGroup
              required property int count
              required property int pid
              required property string name
              required property real cpu
              required property real gpu
              required property real memMb
              required property string ports
              required property real netUpKb
              required property real netDownKb
              width: procList.width
              height: procColumn.rowHeight

                // Selected-row highlight, the way the reference task
                // manager marks the row the footer acts on.
                Rectangle {
                  anchors.fill: parent
                  radius: Style.space(4)
                  color: procColumn.selectedKey === procRow.key
                    ? Commons.Util.alpha(Commons.Color.accent, 0.16) : "transparent"
                  Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
                }

                // Tap, not MouseArea: a TapHandler lets the ListView keep
                // its flick, while a click still selects the row.
                TapHandler {
                  onTapped: {
                    procColumn.selectedKey = procRow.key
                    keyCatcher.forceActiveFocus()
                  }
                }

                Row {
                  anchors.fill: parent
                  spacing: Style.space(2)

                Rectangle {
                  width: procColumn.nameWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: procRow.isGroup
                    ? Commons.Util.alpha(root.foreground, 0.10)
                    : Commons.Util.alpha(root.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(root.foreground, 0.12)

                  MouseArea {
                    anchors.fill: parent
                    enabled: procRow.isGroup
                    cursorShape: procRow.isGroup ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: procColumn.toggleGroup(procRow.name)
                  }

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    text: (procRow.isGroup
                      ? (procColumn.expanded[procRow.name] ? "▾ " : "▸ ")
                      : (procColumn.grouped ? "    └ " : ""))
                      + procRow.name
                      + (procRow.isGroup ? "（" + procRow.count + "）" : "")
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: procRow.isGroup
                  }
                }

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
                    text: procRow.cpu >= 0 ? numbered(procRow.cpu, 1) + "%" : "\u2014"
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: Commons.Util.alpha(root.foreground, 0.75)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Rectangle {
                  width: procColumn.gpuWidth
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
                    text: procRow.gpu >= 0
                      ? numbered(procRow.gpu, 0) + "%" : "\u2014"
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: Commons.Util.alpha(root.foreground, 0.75)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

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
                    text: procRow.memMb >= 0 ? strings.t("values.mb").arg(numbered(procRow.memMb, 0)) : "\u2014"
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: Commons.Util.alpha(root.foreground, 0.75)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Rectangle {
                  width: procColumn.portWidth
                  height: Style.space(22)
                  radius: Style.space(4)
                  color: procRow.ports !== ""
                    ? Commons.Util.alpha(root.foreground, 0.09)
                    : Commons.Util.alpha(root.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(root.foreground, 0.12)

                  Text {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(4)
                    anchors.rightMargin: Style.space(4)
                    textFormat: Text.PlainText
                    // Several ports are shown whole: the column is as wide as
                    // the list needs and the text shrinks instead of eliding.
                    text: procRow.ports !== "" ? procRow.ports : "\u2014"
                    verticalAlignment: Text.AlignVCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Style.font.caption - 2
                    color: Commons.Util.alpha(root.foreground, 0.7)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Rectangle {
                  width: procColumn.downWidth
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
                    text: procRow.netDownKb >= 0 && procRow.netDownKb > 0
                      ? "\u2193 " + root.rateKb(procRow.netDownKb) : "\u2014"
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: procRow.netDownKb >= 0 && procRow.netDownKb > 0
                      ? root.readColour : Commons.Util.alpha(root.foreground, 0.75)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Rectangle {
                  width: procColumn.upWidth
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
                    text: procRow.netUpKb >= 0 && procRow.netUpKb > 0
                      ? "\u2191 " + root.rateKb(procRow.netUpKb) : "\u2014"
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    color: procRow.netUpKb >= 0 && procRow.netUpKb > 0
                      ? root.writeColour : Commons.Util.alpha(root.foreground, 0.75)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

              }
            }
          }

            // The end-task footer, in the style of the reference task
            // manager: the actions live here instead of on every row.
            // "End task" asks first (SIGTERM); "Force end" only appears once
            // that was tried and the target is still there (SIGKILL).
            Row {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              spacing: Style.space(6)

              Text {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Style.space(240)
                textFormat: Text.PlainText
                text: procColumn.selectedKey === "" ? "" : strings.t("proc.selected")
                  .arg(procColumn.selectedName())
                elide: Text.ElideRight
                color: Commons.Util.alpha(root.foreground, 0.65)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }

              Button {
                width: Style.space(110)
                height: Style.space(24)
                text: strings.t("proc.endTask")
                fontSize: Style.font.caption
                foreground: root.foreground
                fontFamily: root.fontFamily
                bordered: true
                enabled: procColumn.selectedKey !== ""
                onClicked: {
                  keyCatcher.forceActiveFocus()
                  procColumn.endSelected(false)
                }
              }

              Button {
                width: Style.space(110)
                height: Style.space(24)
                text: strings.t("proc.forceEnd")
                fontSize: Style.font.caption
                foreground: root.urgent
                fontFamily: root.fontFamily
                bordered: true
                visible: procColumn.armedKey === procColumn.selectedKey
                  && procColumn.selectedAlive
                onClicked: {
                  keyCatcher.forceActiveFocus()
                  procColumn.endSelected(true)
                }
              }
            }

            // The scrollbar, in the shell's own colours: a 4px thumb over a
            // quiet track, and a press or drag on it moves the list. It hides
            // itself when every row fits.
            Item {
              id: procScrollBar
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              anchors.bottomMargin: parent.footerHeight
              width: Style.space(6)
              // Count-based, not contentHeight-based: a model rebuild zeroes
              // contentHeight for a beat and would make the bar flicker.
              visible: procModel.count * (procColumn.rowHeight + Style.space(2))
                > procColumn.listMaxHeight

              readonly property real contentHeight: Math.max(1, procList.contentHeight)
              readonly property real thumbHeight: Math.max(Style.space(20),
                height * Math.min(1, procList.height / contentHeight))

              Rectangle {
                width: parent.width
                height: procScrollBar.thumbHeight
                radius: width / 2
                color: Commons.Util.alpha(root.foreground, procScrollDrag.pressed ? 0.75 : 0.55)
                y: (procScrollBar.height - height) * Math.max(0, Math.min(1,
                  procList.contentY / Math.max(1, procScrollBar.contentHeight - procList.height)))
              }

              MouseArea {
                id: procScrollDrag
                anchors.fill: parent
                // The thumb follows the pointer: its centre maps to contentY.
                function jumpTo(mouseY) {
                  var maxY = procScrollBar.contentHeight - procList.height
                  if (maxY <= 0) return
                  var travel = Math.max(1, procScrollBar.height - procScrollBar.thumbHeight)
                  var frac = Math.max(0, Math.min(1,
                    (mouseY - procScrollBar.thumbHeight / 2) / travel))
                  procList.contentY = frac * maxY
                }
                onPressed: function(mouse) { jumpTo(mouse.y) }
                onPositionChanged: function(mouse) { if (pressed) jumpTo(mouse.y) }
                onClicked: keyCatcher.forceActiveFocus()
              }
            }
          }



          Text {
            id: procKillHint
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("proc.killHint")
            color: Commons.Util.alpha(root.foreground, 0.55)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }

        // ---------- Ports ----------
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.tab === 11

          PanelSeparator { foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("tab.ports")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          // One box per region of the chassis, its name above the frame.
          Repeater {
            model: root.portRegions

            Item {
              required property var modelData

              width: parent.width
              height: regionColumn.implicitHeight + Style.space(10)

              readonly property var entries: root.regionPorts(modelData)
              readonly property var regionData: root.regionRows(modelData)

              Column {
                id: regionColumn
                width: parent.width
                spacing: Style.space(3)

                Text {
                  textFormat: Text.PlainText
                  text: root.regionName(modelData)
                  color: Commons.Util.alpha(root.foreground, 0.65)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                // The frame, drawn here rather than through GroupBox: an
                // inline component has its own scope, and the rows below
                // would lose the region they belong to.
                Rectangle {
                  width: parent.width
                  height: rowsColumn.implicitHeight + Style.space(20)
                  radius: Style.space(8)
                  color: Commons.Util.alpha(root.foreground, 0.05)
                  border.width: 1
                  border.color: Commons.Util.alpha(root.foreground, 0.22)

                  Column {
                    id: rowsColumn
                    x: Style.space(10)
                    y: Style.space(10)
                    width: parent.width - Style.space(20)
                    spacing: Style.space(4)

                    Repeater {
                      model: regionData.kept

                      Column {
                        required property var modelData

                        width: parent.width
                        spacing: Style.space(2)

                        StatRow {
                          width: parent.width
                          label: modelData.entry.label || modelData.entry.usb || modelData.entry.display || modelData.entry.ethernet || ""
                          // A USB socket lists its devices underneath; the
                          // row itself says nothing while something is
                          // attached. A display-only dock has its line below
                          // too. The others say what is plugged in.
                          value: modelData.devices.length > 0
                            ? ""
                            : (root.entryDisplayText(modelData.entry) !== ""
                                ? "" : root.portEntryText(modelData.entry))
                        }

                        Repeater {
                          model: modelData.devices

                          StatRow {
                            required property var modelData
                            width: parent.width
                            label: "\u21b3 " + modelData.name
                            value: root.busText(modelData)
                          }
                        }

                        StatRow {
                          width: parent.width
                          visible: root.entryDisplayText(modelData.entry) !== ""
                            || root.entryDisplayModel(modelData.entry) !== ""
                          label: "\u21b3 " + (root.entryDisplayModel(modelData.entry) !== ""
                            ? root.entryDisplayModel(modelData.entry)
                            : strings.t("ports.display"))
                          value: root.entryDisplayText(modelData.entry)
                        }
                      }
                    }

                    // The sockets nothing is in: one quiet line names them all.
                    StatRow {
                      width: parent.width
                      visible: regionData.emptyNames.length > 0
                      label: regionData.emptyNames.join(" · ")
                      value: regionData.kept.length > 0
                        ? strings.t("ports.empty")
                        : strings.t("ports.allEmpty")
                    }

                    Text {
                      width: parent.width
                      visible: entries.length === 0
                      textFormat: Text.PlainText
                      text: strings.t("ports.regionEmpty")
                      color: Commons.Util.alpha(root.foreground, 0.45)
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }
                }
              }
            }
          }

          // Sockets in use but not recorded in any region yet.
          GroupBox {
            width: parent.width
            visible: root.unmappedSockets.length > 0

            Text {
              textFormat: Text.PlainText
              text: strings.t("ports.unmapped")
              color: Commons.Util.alpha(root.foreground, 0.65)
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Repeater {
              model: root.unmappedSockets

              Column {
                required property var modelData

                width: parent.width
                spacing: Style.space(2)

                StatRow {
                  width: parent.width
                  label: modelData
                  value: ""
                }

                Repeater {
                  model: root.socketDevices(modelData)

                  StatRow {
                    required property var modelData
                    width: parent.width
                    label: "\u21b3 " + modelData.name
                    value: root.busText(modelData)
                  }
                }
              }
            }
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

          GroupBox {
            width: parent.width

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
          }

          GroupBox {
            width: parent.width

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: strings.t("settings.bar")
              color: Commons.Util.alpha(root.foreground, 0.6)
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            ToggleRow {
              glyph: "\uf2db"
              label: strings.t("settings.cpu")
              value: root.barCpu
              onToggled: root.saveSetting("barShowCpu", !root.barCpu)
            }

            ToggleRow {
              glyph: "\uf108"
              label: strings.t("settings.gpu")
              value: root.barGpu
              onToggled: root.saveSetting("barShowGpu", !root.barGpu)
            }

            ToggleRow {
              glyph: "\uf2c9"
              label: strings.t("settings.cpuTemp")
              value: root.barCpuTemp
              onToggled: root.saveSetting("barShowCpuTemp", !root.barCpuTemp)
            }

            ToggleRow {
              glyph: "\uf2c7"
              label: strings.t("settings.gpuTemp")
              value: root.barGpuTemp
              onToggled: root.saveSetting("barShowGpuTemp", !root.barGpuTemp)
            }

            ToggleRow {
              glyph: "\uDB80\uDE10"
              label: strings.t("settings.fan")
              value: root.barFan
              onToggled: root.saveSetting("barShowFan", !root.barFan)
            }

            ToggleRow {
              glyph: "\uDB80\uDF5B"
              label: strings.t("settings.memory")
              value: root.barMemory
              onToggled: root.saveSetting("barShowMemory", !root.barMemory)
            }

            ToggleRow {
              glyph: "\uf0ac"
              label: strings.t("settings.network")
              value: root.barNetwork
              onToggled: root.saveSetting("barShowNetwork", !root.barNetwork)
            }
          }

          GroupBox {
            width: parent.width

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
              value: root.memory !== null && root.memory.swapUsedGb !== null ? strings.t("values.gbPair").arg(numbered(root.memory.swapUsedGb, 1)).arg(numbered(root.memory.swapTotalGb, 1)) : ""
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
              value: root.memory !== null && root.memory.cachedGb !== null ? strings.t("values.gb").arg(numbered(root.memory.cachedGb, 1)) : ""
            }
          }
        }
        }
      }
    }
  }

  // ------------------------------------------------------------ components

  // A switch row: label on the left, a state button on the right. Rows can
  // override the button text; otherwise it uses the shared On/Off labels.
  component ToggleRow: Row {
    id: toggleRow
    property string label: ""
    // The label's colour, for a row whose state is worth colouring. The flag
    // says whether to use it: a colour can never be compared with a string
    // to mean "unset".
    property bool colouredLabel: false
    property color labelColour: Commons.Util.alpha(root.foreground, 0.75)
    // The bar glyph this switch governs, so the page reads like the bar.
    property string glyph: ""
    property bool value: false
    property string onText: ""
    property string offText: ""
    // An optional question mark that opens a floating window with an
    // explanation. The anchor is published so the popup can find it.
    property string helpText: ""
    readonly property Item helpAnchor: helpButton
    signal toggled()

    width: parent ? parent.width : 0
    spacing: Style.space(8)

    // The label and its question mark travel together, so a row with a help
    // mark and one without still put the switch in the same place. The group
    // carries the row's own height so it centres without anchors, which a
    // Row does not allow.
    Row {
      id: toggleLabelGroup
      spacing: Style.space(4)
      height: toggleRow.height

      Text {
        visible: toggleRow.glyph !== ""
        textFormat: Text.PlainText
        text: toggleRow.glyph
        color: Commons.Util.alpha(root.foreground, 0.55)
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: toggleLabel
        textFormat: Text.PlainText
        text: toggleRow.label
        color: toggleRow.colouredLabel
          ? toggleRow.labelColour : Commons.Util.alpha(root.foreground, 0.75)
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        anchors.verticalCenter: parent.verticalCenter
      }

      Rectangle {
        id: helpButton
        width: Style.space(16)
        height: Style.space(16)
        radius: width / 2
        visible: toggleRow.helpText !== ""
        // A Row places its children at the top, so the mark is centred on the
        // label by hand to sit on the same line as the text.
        y: Math.round((toggleLabelGroup.height - height) / 2)
        color: helpHover.containsMouse
          ? Commons.Util.alpha(root.foreground, 0.30)
          : Commons.Util.alpha(root.foreground, 0.14)
        border.width: 1
        border.color: Commons.Util.alpha(root.foreground, 0.18)

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "?"
          color: Commons.Util.alpha(root.foreground, 0.7)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        // The hint is a tooltip: it shows while the pointer rests on the mark.
        MouseArea {
          id: helpHover
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
        }

        PanelToolTip {
          // The tooltip is centred on the mark, so it stays inside the screen.
          parent: helpHover
          x: Math.round((helpHover.width - implicitWidth) / 2)
          y: -implicitHeight - Style.space(4)
          visible: helpHover.containsMouse && toggleRow.helpText !== ""
          text: toggleRow.helpText
        }
      }
    }

    // The spacer takes exactly what is left of the row after the label group
    // and the switch, so the switch never spills past the card's right edge.
    Item {
      width: Math.max(0, toggleRow.width - toggleLabelGroup.width
        - toggleSwitch.width - toggleRow.spacing * 2)
      height: 1
    }

    Button {
      id: toggleSwitch
      width: Style.space(88)
      height: Style.spacing.controlHeight
      text: toggleRow.value
        ? (toggleRow.onText !== "" ? toggleRow.onText : strings.t("cc.on"))
        : (toggleRow.offText !== "" ? toggleRow.offText : strings.t("cc.off"))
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
  // A framed group of settings on a page: the frame is a touch stronger than
  // a content card's, so a block of switches reads as one box.
  component GroupBox: Rectangle {
    id: groupBox
    default property alias contents: groupContent.data
    readonly property real padding: Style.space(10)

    color: Commons.Util.alpha(root.foreground, 0.05)
    radius: Style.space(8)
    border.width: 1
    border.color: Commons.Util.alpha(root.foreground, 0.22)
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
  PanelWindow {
    id: floatPanel
    visible: root.floating && root.opened
    anchors { top: false; bottom: false; left: false; right: false }
    WlrLayershell.layer: root.pinned ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    exclusiveZone: -1
    color: "transparent"

    implicitWidth: root.floatW
    implicitHeight: root.floatH
    margins.left: root.floatX
    margins.top: root.floatY

    onVisibleChanged: {
      if (!visible) return
      var scr = floatPanel.screen
      if (!scr) return
      if (root.floatX <= 0 && root.floatY <= 0) {
        root.floatX = Math.max(0, (scr.width - floatPanel.implicitWidth) / 2)
        root.floatY = 80
      }
      root.floatX = Math.max(0, Math.min(scr.width - floatPanel.implicitWidth, root.floatX))
      root.floatY = Math.max(0, Math.min(scr.height - floatPanel.implicitHeight, root.floatY))
    }

    Rectangle {
      id: floatCard
      anchors.fill: parent
      radius: Style.space(10)
      color: Commons.Color.popups.background
      border.width: 1
      border.color: Commons.Color.popups.border
      clip: true

      // Drag handle: grab the strip and the window follows the pointer.
      Rectangle {
        id: dragStrip
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: Style.space(24)
        color: Commons.Util.alpha(root.foreground, 0.07)

        Text {
          anchors.left: parent.left
          anchors.leftMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("panel.title")
          color: Commons.Util.alpha(root.foreground, 0.6)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          width: parent.width - Style.space(180)
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.SizeAllCursor
          property real pressX: 0
          property real pressY: 0
          property real baseX: 0
          property real baseY: 0
          onPressed: function(mouse) {
            pressX = mouse.x; pressY = mouse.y
            baseX = root.floatX; baseY = root.floatY
          }
          onPositionChanged: function(mouse) {
            if (!pressed) return
            var scr = floatPanel.screen
            var maxX = scr ? scr.width : 4000
            var maxY = scr ? scr.height : 4000
            root.floatX = Math.max(0, Math.min(maxX - floatPanel.implicitWidth, baseX + mouse.x - pressX))
            root.floatY = Math.max(0, Math.min(maxY - floatPanel.implicitHeight, baseY + mouse.y - pressY))
          }
        }

        Row {
          anchors.right: parent.right
          anchors.rightMargin: Style.space(6)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(12)

          Text {
            textFormat: Text.PlainText
            text: root.pinned ? strings.t("panel.unpin") : strings.t("panel.pin")
            color: root.pinned ? Commons.Color.accent : Commons.Util.alpha(root.foreground, 0.75)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            anchors.verticalCenter: parent.verticalCenter

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.pinned = !root.pinned
            }
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("panel.embed")
            color: Commons.Util.alpha(root.foreground, 0.75)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            anchors.verticalCenter: parent.verticalCenter

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.embedFloating()
            }
          }

          Text {
            textFormat: Text.PlainText
            text: "X"
            color: Commons.Util.alpha(root.foreground, 0.75)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            anchors.verticalCenter: parent.verticalCenter

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.close()
            }
          }
        }
      }

      // Corner resize grip: drag to change the window size. The loader
      // content reflows with the size, since its height cap follows floatH.
      Rectangle {
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: Style.space(18)
        height: Style.space(18)
        color: gripHover.containsMouse
          ? Commons.Util.alpha(root.foreground, 0.14) : "transparent"

        HoverHandler { id: gripHover }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "<X>"
          color: Commons.Util.alpha(root.foreground, gripHover.containsMouse ? 0.8 : 0.4)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.SizeFDiagCursor
          property real pressX: 0
          property real pressY: 0
          property real baseW: 0
          property real baseH: 0
          onPressed: function(mouse) {
            pressX = mouse.x; pressY = mouse.y
            baseW = root.floatW; baseH = root.floatH
          }
          onPositionChanged: function(mouse) {
            if (!pressed) return
            var scr = floatPanel.screen
            var maxX = (scr ? scr.width : 4000) - Style.space(40)
            var maxY = (scr ? scr.height : 4000) - Style.space(40)
            root.floatW = Math.max(Style.space(420), Math.min(maxX, baseW + mouse.x - pressX))
            root.floatH = Math.max(Style.space(360), Math.min(maxY, baseH + mouse.y - pressY))
            var scrW = scr ? scr.width : 4000
            var scrH = scr ? scr.height : 4000
            root.floatX = Math.max(0, Math.min(scrW - root.floatW, root.floatX))
            root.floatY = Math.max(0, Math.min(scrH - root.floatH, root.floatY))
          }
        }
      }

      Loader {
        anchors.top: dragStrip.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Style.space(6)
        sourceComponent: panelContent
        focus: true
      }
    }
  }
}