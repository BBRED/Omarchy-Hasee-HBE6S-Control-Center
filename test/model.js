// Regression coverage for Model.js, runnable with plain node so it needs no
// shell: `node test/model.js`.
//
// The case that matters is a GPU model name. It comes from nvidia-smi or lspci,
// which means the machine, which means it can be anything: a name shaped like
// `<img src="https://example.invalid/tracker">` would load a remote image if it
// ever reached a Text left on AutoText or a shared tooltip.

const fs = require("fs")
const path = require("path")
const vm = require("vm")

const sandbox = {}
vm.createContext(sandbox)
vm.runInContext(fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8"), sandbox)

function check(condition, what) {
  if (!condition) {
    console.error("model test failed: " + what)
    process.exit(1)
  }
}

// ---------------------------------------------------------------- plain()

check(sandbox.plain("<img src=\"https://example.invalid/t.png\">") ===
  "img src=https://example.invalid/t.png", "markup characters are stripped")
check(sandbox.plain("NVIDIA GeForce RTX 4060 Laptop GPU") === "NVIDIA GeForce RTX 4060 Laptop GPU",
  "a plain name survives untouched")
check(sandbox.plain(null) === "" && sandbox.plain(undefined) === "", "null and undefined become empty")
check(sandbox.plain("a\nb\tc\u0007d") === "a b c d", "control characters become spaces")
check(sandbox.plain("   padded   ") === "padded", "surrounding space is trimmed")
check(sandbox.plain("x".repeat(200)).length === 64, "long names are capped")

// ------------------------------------------------------------- parseStats()

check(sandbox.parseStats("not json") === null, "invalid JSON is rejected")
check(sandbox.parseStats("[]") === null, "a non-object payload is rejected")
check(sandbox.parseStats("{}") !== null, "an empty object still yields a shell")

const stats = sandbox.parseStats(JSON.stringify({
  cpu: { usage: 12.5, temp: 61, load: [1.5, 1.2, 1.0, 9], cores: 32 },
  gpu: {
    name: "<b>RTX</b>",
    usage: 40,
    temp: 49,
    fan: null,
    power: 7.5,
    vramUsed: 512,
    vramTotal: 8188
  },
  fan: { rpm: 2400, label: "coretemp", mode: "auto" },
  ecFan: false,
  memory: { usage: 68, usedGb: 20.9, totalGb: 31.1 }
}))
check(stats !== null, "a normal payload parses")
check(stats.cpu.usage === 12.5 && stats.cpu.temp === 61 && stats.cpu.cores === 32, "cpu figures survive")
check(stats.cpu.load.length === 3, "load is capped at three averages")
check(stats.gpu.name === "bRTX/b", "the GPU name is neutralized")
check(stats.gpu.vramUsed === 512 && stats.gpu.vramTotal === 8188, "VRAM numbers survive")
check(stats.fan.rpm === 2400 && stats.fan.label === "coretemp", "the fan reading survives")
check(stats.fan.mode === "auto", "the cooling mode survives")
check(stats.memory.usage === 68, "the memory reading survives")
check(stats.ecFan === false, "the EC hint defaults to false")

// Out-of-range and unreadable figures must not become plausible numbers.
const weird = sandbox.parseStats(JSON.stringify({
  cpu: { usage: 400, temp: -300, load: ["x", null, 2], cores: "abc" },
  gpu: { usage: -5, temp: 900, fan: 5000, power: -1, vramUsed: 1e12, vramTotal: null },
  fan: { label: "no rpm here" },
  memory: { usage: null }
}))
check(weird.cpu.usage === null && weird.cpu.temp === null && weird.cpu.cores === null,
  "impossible cpu figures are dropped")
check(weird.cpu.load.length === 1 && weird.cpu.load[0] === 2, "only readable load averages are kept")
check(weird.gpu.usage === null && weird.gpu.temp === null && weird.gpu.fan === null,
  "impossible gpu figures are dropped")
check(weird.gpu.power === null && weird.gpu.vramUsed === null && weird.gpu.vramTotal === null,
  "impossible power and VRAM figures are dropped")
check(weird.fan === null, "a fan reading without rpm is dropped")
check(weird.memory === null, "a memory payload without usage is dropped")

const stopped = sandbox.parseStats(JSON.stringify({ fan: { rpm: 0, label: "ec" }, ecFan: false }))
check(stopped.fan !== null && stopped.fan.rpm === 0, "a stopped fan is a real reading")
const ecMode = sandbox.parseStats(JSON.stringify({ fan: { rpm: 1450, label: "ec", mode: "max" } }))
check(ecMode.fan.mode === "max", "the maximum-cooling latch survives")

const twoFans = sandbox.parseStats(JSON.stringify({
  fan: { rpm: 1450, label: "ec", mode: "auto" },
  fan2: { rpm: 980, label: "ec", mode: "auto" }
}))
check(twoFans.fan.rpm === 1450 && twoFans.fan2.rpm === 980, "both fans survive parsing")
check(twoFans.fan2.label === "ec", "the second fan carries its source")
const badFan2 = sandbox.parseStats(JSON.stringify({ fan: { rpm: 1450 }, fan2: { rpm: -3 } }))
check(badFan2.fan2 === null, "an impossible second fan is dropped")
const oneFan = sandbox.parseStats(JSON.stringify({ fan: { rpm: 1450, label: "amdgpu" } }))
check(oneFan.fan2 === null, "a single-fan source has no second fan")
const bogusMode = sandbox.parseStats(JSON.stringify({ fan: { rpm: 1450, label: "ec", mode: "<b>max</b>" } }))
check(bogusMode.fan.mode === "", "an unexpected mode value is dropped")
const hwmonFan = sandbox.parseStats(JSON.stringify({ fan: { rpm: 1200, label: "amdgpu" } }))
check(hwmonFan.fan.mode === "", "a source without a mode leaves it empty")
const ecOnly = sandbox.parseStats(JSON.stringify({ fan: null, ecFan: true }))
check(ecOnly.fan === null && ecOnly.ecFan === true, "the EC hint survives parsing")
check(ecOnly.ecReader === false, "an uninstalled reader defaults to false")
const installed = sandbox.parseStats(JSON.stringify({ fan: { rpm: 1450, label: "ec", mode: "max" }, ecReader: true }))
check(installed.ecReader === true && installed.ecFan === false, "an installed reader is reported")

// Control-center state: mode/power are numbers, the switches become booleans.
const cc = sandbox.parseStats(JSON.stringify({
  fan: { rpm: 2301, label: "ec", role: "cpu" },
  fan2: { rpm: 2321, label: "ec", role: "gpu" },
  ec: { mode: 3, power: 3, fanfull: 1, aou: 0 }
}))
check(cc.ec.mode === 3 && cc.ec.power === 3, "the control-center numbers survive")
check(cc.ec.fanfull === true && cc.ec.aou === false, "the switches become booleans")
check(cc.fan.role === "cpu" && cc.fan2.role === "gpu", "fan roles survive")
const badCc = sandbox.parseStats(JSON.stringify({ ec: { mode: 9, power: -1, fanfull: "x" } }))
check(badCc.ec.mode === null && badCc.ec.power === null && badCc.ec.fanfull === false,
  "impossible control-center values are dropped")
const badRole = sandbox.parseStats(JSON.stringify({ fan: { rpm: 100, role: "<b>cpu</b>" } }))
check(badRole.fan.role === "", "an unexpected role is dropped")

// Battery, display and the two newer control-center fields.
const extras = sandbox.parseStats(JSON.stringify({
  ec: { mode: 2, power: 3, fanfull: 0, aou: 0, oc: { core: 100, mem: 400 }, wcharge: 1 },
  battery: { capacity: 95, state: "Not charging", power: 0, health: 80.8, cycles: 31 },
  display: { temperature: 3500 }
}))
check(extras.battery.capacity === 95 && extras.battery.health === 80.8, "battery readings survive")
check(extras.battery.state === "Not charging", "battery state survives")
check(extras.display.temperature === 3500, "the display temperature survives")
check(extras.ec.oc.core === 100 && extras.ec.oc.mem === 400, "GPU offsets survive")
check(extras.ec.wcharge === 1, "the remembered wireless charge survives")
const oddExtras = sandbox.parseStats(JSON.stringify({
  ec: { mode: 2, oc: { core: -9999, mem: "x" }, wcharge: 7 },
  battery: { capacity: 300, health: -1 },
  display: { temperature: 99999 }
}))
check(oddExtras.ec.oc === null, "impossible GPU offsets are dropped")
check(oddExtras.ec.wcharge === null, "an impossible wireless value is dropped")
check(oddExtras.battery === null, "an impossible battery reading is dropped")
check(oddExtras.display.temperature === null, "an impossible temperature is dropped")

// Lighting: zones survive with their values; bad zones/values are dropped.
const lit = sandbox.parseStats(JSON.stringify({
  ec: { mode: 2, lighting: {
    zones: [
      { zone: 0, effect: 6, brightness: 128, speed: 3, orientation: 0, r: 255, g: 186, b: 0 },
      { zone: 9, effect: 0, brightness: 128 },
      { zone: 1, effect: 99, brightness: 999, r: -5, g: 0, b: 0 }
    ],
    winlock: 1, kbdled: 0
  } }
}))
check(lit.ec.lighting.zones.length === 2, "only plausible zones survive")
check(lit.ec.lighting.zones[0].effect === 6 && lit.ec.lighting.zones[0].g === 186,
  "zone values survive")
check(lit.ec.lighting.zones[1].effect === null && lit.ec.lighting.zones[1].brightness === null,
  "impossible zone values become null")
check(lit.ec.lighting.winlock === 1 && lit.ec.lighting.kbdled === 0, "the two switches survive")
const noLight = sandbox.parseStats(JSON.stringify({ ec: { mode: 2 } }))
check(noLight.ec.lighting === null, "no lighting block means no lighting")

check(sandbox.fraction(50, 100) === 0.5, "fraction is value over max")
check(sandbox.fraction(null, 100) === 0, "a missing figure fills nothing")
check(sandbox.level(95, 80, 90) === 2 && sandbox.level(85, 80, 90) === 1 && sandbox.level(50, 80, 90) === 0,
  "levels map to cool, warm, hot")

console.log("model test ok")