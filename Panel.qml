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
    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      // While the process search box holds focus its keys are text, not
      // panel shortcuts: typing "j" must not scroll the list.
      blocked: processPage.searchActive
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
        // ---------- OverviewPage ----------
        OverviewPage {
          width: parent.width
          visible: root.tab === 0
          panel: root
          keyCatcher: keyCatcher
        }
        // ---------- CpuPage ----------
        CpuPage {
          width: parent.width
          visible: root.tab === 1
          panel: root
          keyCatcher: keyCatcher
        }
        // ---------- GpuPage ----------
        GpuPage {
          width: parent.width
          visible: root.tab === 2
          panel: root
          keyCatcher: keyCatcher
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
              panel: root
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
              panel: root
            label: strings.t("cc.fanfull")
            value: !!root.ec && root.ec.fanfull
            onToggled: root.toggleFanFull()
          }

          }
        }
        // ---------- ControlPage ----------
        ControlPage {
          width: parent.width
          visible: root.tab === 9
          panel: root
          keyCatcher: keyCatcher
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
              panel: root
            width: parent.width
            visible: root.battery !== null

            Meter {
                panel: root
              visible: root.battery !== null
              label: strings.t("battery.level")
              value: root.battery ? root.percent(root.battery.capacity) : ""
              split: root.battery ? batteryStateText(root.battery.state) : ""
              fraction: root.battery ? root.battery.capacity / 100 : 0
            }
          }

          CardBox {
              panel: root
            width: parent.width
            visible: root.battery !== null

            StatRow {
                panel: root
              visible: root.battery !== null && root.battery.power !== null
              label: strings.t("battery.power")
              value: root.battery && root.battery.power !== null ? watts(root.battery.power) : ""
            }

            StatRow {
                panel: root
              visible: root.battery !== null && root.battery.health !== null
              label: strings.t("battery.health")
              value: root.battery && root.battery.health !== null ? numbered(root.battery.health, 1) + "%" : ""
            }

            StatRow {
                panel: root
              visible: root.battery !== null && root.battery.cycles !== null
              label: strings.t("battery.cycles")
              value: root.battery && root.battery.cycles !== null ? numbered(root.battery.cycles, 0) : ""
            }

            // Where the machine gets its power: the adapter or the pack.
            StatRow {
                panel: root
              visible: root.ec !== null
              label: strings.t("cc.power")
              value: root.ec && root.ec.power === 3 ? strings.t("cc.adapter") : strings.t("cc.battery")
            }
          }
        }
        // ---------- DiskPage ----------
        DiskPage {
          width: parent.width
          visible: root.tab === 4
          panel: root
          keyCatcher: keyCatcher
        }
        // ---------- NetworkPage ----------
        NetworkPage {
          width: parent.width
          visible: root.tab === 5
          panel: root
          keyCatcher: keyCatcher
        }
        // ---------- KeyboardPage ----------
        KeyboardPage {
          width: parent.width
          visible: root.tab === 7
          panel: root
          keyCatcher: keyCatcher
        }
        // ---------- ProcessPage ----------
        ProcessPage {
          id: processPage
          width: parent.width
          visible: root.tab === 6
          panel: root
          keyCatcher: keyCatcher
        }
        // ---------- PortsPage ----------
        PortsPage {
          width: parent.width
          visible: root.tab === 11
          panel: root
          keyCatcher: keyCatcher
        }
        // ---------- SettingsPage ----------
        SettingsPage {
          width: parent.width
          visible: root.tab === 10
          panel: root
          keyCatcher: keyCatcher
        }
        // ---------- MemoryPage ----------
        MemoryPage {
          width: parent.width
          visible: root.tab === 3
          panel: root
          keyCatcher: keyCatcher
        }
        }
      }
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