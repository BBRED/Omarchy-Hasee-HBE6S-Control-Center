// Interprets one sysstat poll. Every figure is optional: a machine with no fan
// sensor or no readable GPU reports null, and the widget leaves that row out
// rather than drawing a zero it did not measure.
//
// A GPU model name came out of the machine (nvidia-smi or lspci), so it goes
// through plain() before any Text or tooltip gets near it: an AutoText sink
// would otherwise load a remote image from a name shaped like markup.

function plain(value) {
  var text = String(value == null ? "" : value)
  text = text.replace(/[<>&"\\]/g, "")
  text = text.replace(/[\u0000-\u001f\u007f]/g, " ")
  text = text.replace(/^\s+|\s+$/g, "")
  if (text.length > 64) text = text.slice(0, 64)
  return text
}

// A finite number inside [min, max], or null. Out-of-range values are treated
// as unreadable rather than clamped, so a sensor that reports 0 or 6553.5 for
// "no reading" never becomes a plausible-looking figure.
function num(value, min, max) {
  var n = typeof value === "number" ? value : parseFloat(value)
  if (!isFinite(n)) return null
  if (typeof min === "number" && n < min) return null
  if (typeof max === "number" && n > max) return null
  return n
}

// A whole number inside [min, max], or null. A pid or a count is not a
// measurement, so a fractional or out-of-range value is dropped rather than
// rounded into something that looks real.
function intIn(value, min, max) {
  var n = typeof value === "number" ? value : parseFloat(value)
  if (!isFinite(n) || Math.floor(n) !== n) return null
  if (n < min || n > max) return null
  return n
}

// The sockets on the machine: a display connector, the wired network socket,
// the USB bus and the headset jack, each with what is plugged into it.
function readPorts(ports) {
  var out = []
  if (!Array.isArray(ports)) return out
  for (var i = 0; i < ports.length && out.length < 32; i++) {
    var p = ports[i]
    if (!p || typeof p !== "object") continue
    var kind = plain(p.kind).slice(0, 16)
    if (!kind) continue
    out.push({
      kind: kind,
      name: plain(p.name).slice(0, 64),
      state: plain(p.state).slice(0, 24),
      detail: plain(p.detail).slice(0, 64),
      // The bus-port the device hangs off, which names its socket.
      socket: plain(p.socket).slice(0, 32),
      // The hub a device sits behind, when it is not plugged in directly.
      hub: plain(p.hub).slice(0, 48),
      // The link speed of a USB device, in Mbps.
      speed: plain(p.speed).slice(0, 12),
      // The model a part reports about itself, from the product string or
      // the hardware database; empty when the device declares none.
      model: plain(p.model).slice(0, 96),
      // The bus a part sits on, with the rate of that link.
      bus: plain(p.bus).slice(0, 32)
    })
  }
  return out
}

// The disks behind the aggregate rate: one row per whole drive.
function readDrives(drives) {
  var out = []
  if (!Array.isArray(drives)) return out
  for (var i = 0; i < drives.length && out.length < 4; i++) {
    var d = drives[i]
    if (!d || typeof d !== "object") continue
    var name = plain(d.name).slice(0, 32)
    if (!name) continue
    out.push({
      name: name,
      readMb: num(d.readMb, 0, 1e7),
      writeMb: num(d.writeMb, 0, 1e7),
      sizeGb: num(d.sizeGb, 0, 1e6),
      // The drive's temperature, when the kernel exposes one.
      tempC: num(d.tempC, -20, 150)
    })
  }
  return out
}

function readStringList(list, limit) {
  var values = []
  if (!Array.isArray(list)) return values
  for (var i = 0; i < list.length && values.length < limit; i++) {
    var text = plain(list[i]).slice(0, 32)
    if (text && values.indexOf(text) === -1) values.push(text)
  }
  return values
}

// The mounted filesystems the disk page lists, one row per device as the
// collector already deduped them. A mount point is a path from the machine, so
// it goes through plain() before any Text or tooltip sees it.
function readMounts(mounts) {
  var out = []
  if (!Array.isArray(mounts)) return out
  for (var i = 0; i < mounts.length && out.length < 4; i++) {
    var m = mounts[i]
    if (!m || typeof m !== "object") continue
    var mount = plain(m.mount).slice(0, 96)
    if (!mount) continue
    out.push({
      mount: mount,
      device: plain(m.device).slice(0, 96),
      // The whole drive the filesystem lives on, so a page can name the disk.
      drive: plain(m.drive).slice(0, 32),
      fstype: plain(m.fstype).slice(0, 24),
      usage: num(m.usage, 0, 100),
      usedGb: num(m.usedGb, 0, 1e6),
      totalGb: num(m.totalGb, 0, 1e6)
    })
  }
  return out
}

// The process page: every live process, with its instantaneous CPU, GPU share,
// memory, ports and socket rates. Wrong numbers become null and a pid that
// cannot exist drops the row; names come out of the machine and lose their
// markup like a GPU name does. The collector keeps no order of its own, so the
// sort by CPU is repeated here, and the defensive cap only stops a collector
// gone wrong from handing the panel an endless list.
function readProcs(procs, cores) {
  var out = []
  if (!Array.isArray(procs)) return out
  // Percent of one core, so a busy machine can exceed 100; the cap keeps a
  // counter jump from drawing a bar with no meaning.
  var cap = typeof cores === "number" && cores > 0 ? cores * 100 : 100 * 1024
  for (var i = 0; i < procs.length; i++) {
    var p = procs[i]
    if (!p || typeof p !== "object") continue
    var pid = intIn(p.pid, 1, 4194304)
    if (pid === null) continue
    out.push({
      pid: pid,
      name: plain(p.name),
      cpu: num(p.cpu, 0, cap),
      // SM utilisation from the driver's process monitor, null when the
      // driver does not list the pid.
      gpu: num(p.gpu, 0, 100),
      // The i915 driver publishes no per-client busy percentage; the root
      // bridge can only tell us which pids hold an iGPU client.
      igpu: p.igpu === true,
      memMb: num(p.memMb, 0, 1e7),
      memPct: num(p.memPct, 0, 100),
      // The ports the process listens on, comma separated.
      ports: plain(p.ports).slice(0, 120),
      netUpKb: num(p.netUpKb, 0, 1e7),
      netDownKb: num(p.netDownKb, 0, 1e7)
    })
  }
  out.sort(function (a, b) {
    var x = a.cpu === null ? -1 : a.cpu
    var y = b.cpu === null ? -1 : b.cpu
    return y - x
  })
  return out.slice(0, 2048)
}

// One bar per logical CPU on the CPU page. The collector caps and orders the
// list, and this repeats both: an index that cannot exist drops the row, an
// impossible usage becomes null rather than a plausible-looking bar, and the
// list never grows past 64 entries however the machine reports its cores.
function readCores(list) {
  var out = []
  if (!Array.isArray(list)) return out
  for (var i = 0; i < list.length && out.length < 64; i++) {
    var c = list[i]
    if (!c || typeof c !== "object") continue
    var index = intIn(c.index, 0, 63)
    if (index === null) continue
    out.push({ index: index, usage: num(c.usage, 0, 100) })
  }
  out.sort(function (a, b) { return a.index - b.index })
  return out.slice(0, 64)
}

function fraction(value, max) {
  var n = num(value, 0, max)
  if (n === null || max <= 0) return 0
  return n / max
}

// 0 normal, 1 warm, 2 hot. The widget uses it to pick a colour.
function level(value, warn, hot) {
  var n = num(value, -1000, 100000)
  if (n === null) return 0
  if (n >= hot) return 2
  if (n >= warn) return 1
  return 0
}

function readFan(fan) {
  if (!fan || typeof fan !== "object") return null
  var rpm = num(fan.rpm, 0, 100000)
  if (rpm === null) return null
  return {
    rpm: rpm,
    label: plain(fan.label),
    // CPU / GPU when the EC bridge knows which fan is which.
    role: fan.role === "cpu" ? "cpu" : (fan.role === "gpu" ? "gpu" : ""),
    // Only the EC reader knows the cooling-mode latch; other sources leave it
    // empty so the panel shows the speed alone.
    mode: fan.mode === "max" ? "max" : (fan.mode === "auto" ? "auto" : "")
  }
}

// Lighting state: the zones the controller answered for, plus the two switches
// that have no read command (their last set value only).
function readLighting(lighting) {
  if (!lighting || typeof lighting !== "object") return null
  var zones = []
  if (Array.isArray(lighting.zones)) {
    var count = Math.min(lighting.zones.length, 4)
    for (var i = 0; i < count; i++) {
      var z = lighting.zones[i]
      if (!z || typeof z !== "object") continue
      var zone = num(z.zone, 0, 3)
      if (zone === null) continue
      zones.push({
        zone: Math.round(zone),
        effect: num(z.effect, 0, 7),
        brightness: num(z.brightness, 0, 255),
        speed: num(z.speed, 0, 15),
        orientation: num(z.orientation, 0, 1),
        r: num(z.r, 0, 255),
        g: num(z.g, 0, 255),
        b: num(z.b, 0, 255)
      })
    }
  }
  var blocked = typeof lighting.blocked === "string" ? plain(lighting.blocked).slice(0, 64) : ""
  return {
    zones: zones,
    winlock: lighting.winlock === 1 ? 1 : (lighting.winlock === 0 ? 0 : null),
    kbdled: lighting.kbdled === 1 ? 1 : (lighting.kbdled === 0 ? 0 : null),
    blocked: blocked,
    disabled: lighting.disabled === true
  }
}

function parseStats(raw) {
  var data
  try {
    data = JSON.parse(String(raw || ""))
  } catch (e) {
    return null
  }
  if (!data || typeof data !== "object" || Array.isArray(data)) return null

  var out = {
    cpu: { usage: null, temp: null, load: [], cores: null },
    gpu: null,
    igpu: null,
    fan: null,
    fan2: null,
    ec: null,
    battery: null,
    display: null,
    memory: null,
    procs: []
  }

  var cpu = data.cpu
  if (cpu && typeof cpu === "object") {
    out.cpu.usage = num(cpu.usage, 0, 100)
    out.cpu.temp = num(cpu.temp, -40, 150)
    out.cpu.cores = num(cpu.cores, 0, 4096)
    out.cpu.power = num(cpu.power, 0, 500)
    out.cpu.freqCur = num(cpu.freqCur, 0, 20000)
    out.cpu.freqMax = num(cpu.freqMax, 0, 20000)
    out.cpu.pl1 = num(cpu.pl1, 0, 1000)
    out.cpu.pl2 = num(cpu.pl2, 0, 2000)
    out.cpu.maxPerfPct = num(cpu.maxPerfPct, 1, 100)
    out.cpu.noTurbo = cpu.noTurbo === 1 ? true : (cpu.noTurbo === 0 ? false : null)
    // Absent when the machine could not report core counters, so a page draws
    // no chart rather than sixty-four empty bars.
    if (Array.isArray(cpu.perCore)) out.cpu.perCore = readCores(cpu.perCore)
    out.cpu.epp = typeof cpu.epp === "string" && /^[a-z_]{4,24}$/.test(cpu.epp) ? cpu.epp : ""
    if (Array.isArray(cpu.load)) {
      for (var i = 0; i < Math.min(cpu.load.length, 3); i++) {
        var l = num(cpu.load[i], 0, 100000)
        if (l !== null) out.cpu.load.push(l)
      }
    }
  }

  var gpu = data.gpu
  if (gpu && typeof gpu === "object") {
    var gpuName = plain(gpu.name)
    var vramTotal = num(gpu.vramTotal, 0, 1e9)
    out.gpu = {
      name: gpuName,
      usage: num(gpu.usage, 0, 100),
      temp: num(gpu.temp, -40, 150),
      fan: num(gpu.fan, 0, 100),
      power: num(gpu.power, 0, 2000),
      vramUsed: num(gpu.vramUsed, 0, 1e9),
      vramTotal: vramTotal,
      freqCur: num(gpu.freqCur, 0, 10000),
      freqMax: num(gpu.freqMax, 0, 10000),
      powerDefLimit: num(gpu.powerDefLimit, 0, 1000),
      powerMaxLimit: num(gpu.powerMaxLimit, 0, 1000)
    }
  }

  // iGPU figures are optional: the bridge is what can read i915 debugfs, and
  // the overview only draws this card in hybrid mode.
  var igpu = data.igpu
  if (igpu && typeof igpu === "object") {
    out.igpu = {
      usage: num(igpu.usage, 0, 100),
      temp: num(igpu.temp, -40, 150),
      tempMax: num(igpu.tempMax, -40, 150),
      memUsedMb: num(igpu.memUsedMb, 0, 1e6),
      memStolenMb: num(igpu.memStolenMb, 0, 1e6),
      clients: num(igpu.clients, 0, 10000),
      topClients: readStringList(igpu.topClients, 3),
      clientPids: Array.isArray(igpu.clientPids)
        ? igpu.clientPids.filter(function(p) { return typeof p === "number" }).slice(0, 64)
        : [],
      displays: readStringList(igpu.displays, 4),
      activePipes: num(igpu.activePipes, 0, 8),
      freq: num(igpu.freq, 0, 10000),
      freqMax: num(igpu.freqMax, 0, 10000),
      // Package-wide watts: the GT shares the die with the CPU, so no
      // GT-only sensor exists to report a truer number.
      power: num(igpu.power, 0, 1000)
    }
  }

  // A tachometer that reads 0 is a stopped fan, not a missing sensor: hwmon
  // zeros are filtered out in the reader, so 0 here came from the EC.
  out.fan = readFan(data.fan)
  // The EC on this machine reports a second fan; most sources do not.
  out.fan2 = readFan(data.fan2)

  // The vendor control-center state the root bridge publishes: thermal mode,
  // power source, and the two switches.
  var ec = data.ec
  if (ec && typeof ec === "object") {
    var mode = num(ec.mode, 1, 3)
    var oc = ec.oc
    out.ec = {
      mode: mode === null ? null : Math.round(mode),
      power: num(ec.power, 0, 255),
      fanfull: ec.fanfull === 1 || ec.fanfull === true,
      aou: ec.aou === 1 || ec.aou === true,
      // GPU clock offsets: present when NVML is usable on this machine.
      oc: oc && typeof oc === "object" && num(oc.core) !== null && num(oc.mem) !== null
        ? { core: num(oc.core, -2000, 2000), mem: num(oc.mem, -4000, 8000) }
        : null,
      lighting: readLighting(ec.lighting)
    }
  }

  // The tachometer is in the embedded controller and nothing could read it:
  // the panel offers the reader instead of claiming the machine has no sensor.
  out.ecFan = data.ecFan === true
  // The privileged reader is installed, whether or not it could be used.
  out.ecReader = data.ecReader === true

  var battery = data.battery
  if (battery && typeof battery === "object") {
    var capacity = num(battery.capacity, 0, 100)
    if (capacity !== null) {
      out.battery = {
        capacity: Math.round(capacity),
        state: plain(battery.state),
        power: num(battery.power, 0, 1000),
        health: num(battery.health, 0, 200),
        cycles: num(battery.cycles, 0, 100000)
      }
    }
  }

  var display = data.display
  if (display && typeof display === "object") {
    var temperature = num(display.temperature, 1000, 12000)
    out.display = { temperature: temperature === null ? null : Math.round(temperature) }
  }

  var memory = data.memory
  if (memory && typeof memory === "object") {
    var usage = num(memory.usage, 0, 100)
    if (usage !== null) {
      out.memory = {
        usage: usage,
        usedGb: num(memory.usedGb, 0, 1e6),
        totalGb: num(memory.totalGb, 0, 1e6),
        availableGb: num(memory.availableGb, 0, 1e6),
        cachedGb: num(memory.cachedGb, 0, 1e6),
        buffersGb: num(memory.buffersGb, 0, 1e6),
        swapTotalGb: num(memory.swapTotalGb, 0, 1e6),
        swapUsedGb: num(memory.swapUsedGb, 0, 1e6),
        swapUsage: num(memory.swapUsage, 0, 100)
      }
    }
  }

  var disk = data.disk
  if (disk && typeof disk === "object") {
    out.disk = {
      readMb: num(disk.readMb, 0, 1e7),
      writeMb: num(disk.writeMb, 0, 1e7),
      usage: num(disk.usage, 0, 100),
      usedGb: num(disk.usedGb, 0, 1e6),
      totalGb: num(disk.totalGb, 0, 1e6),
      drives: readDrives(disk.drives),
      mounts: readMounts(disk.mounts)
    }
  }

  var net = data.net
  if (net && typeof net === "object") {
    var ifaces = []
    if (Array.isArray(net.interfaces)) {
      var ifaceCount = Math.min(net.interfaces.length, 6)
      for (var n = 0; n < ifaceCount; n++) {
        var it = net.interfaces[n]
        if (!it || typeof it !== "object") continue
        var itName = plain(it.name).slice(0, 24)
        if (itName === "") continue
        ifaces.push({
          name: itName,
          rxKb: num(it.rxKb, 0, 1e9),
          txKb: num(it.txKb, 0, 1e9)
        })
      }
    }
    out.net = {
      rxKb: num(net.rxKb, 0, 1e9),
      txKb: num(net.txKb, 0, 1e9),
      iface: plain(net.iface).slice(0, 24),
      interfaces: ifaces
    }
  }

  // The process list is always an array, so a page can iterate it without a
  // null check, and the CPU cap uses the core count above.
  out.procs = readProcs(data.procs, out.cpu.cores)
  // The sockets are an array for the same reason.
  out.ports = readPorts(data.ports)

  return out
}