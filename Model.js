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
    fan: null,
    fan2: null,
    ec: null,
    battery: null,
    display: null,
    memory: null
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
      vramTotal: vramTotal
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
        totalGb: num(memory.totalGb, 0, 1e6)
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
      totalGb: num(disk.totalGb, 0, 1e6)
    }
  }

  var net = data.net
  if (net && typeof net === "object") {
    out.net = {
      rxKb: num(net.rxKb, 0, 1e9),
      txKb: num(net.txKb, 0, 1e9),
      iface: plain(net.iface).slice(0, 24)
    }
  }

  return out
}