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
  ec: { mode: 2, power: 3, fanfull: 0, aou: 0, oc: { core: 100, mem: 400 } },
  battery: { capacity: 95, state: "Not charging", power: 0, health: 80.8, cycles: 31 },
  display: { temperature: 3500 }
}))
check(extras.battery.capacity === 95 && extras.battery.health === 80.8, "battery readings survive")
check(extras.battery.state === "Not charging", "battery state survives")
check(extras.display.temperature === 3500, "the display temperature survives")
check(extras.ec.oc.core === 100 && extras.ec.oc.mem === 400, "GPU offsets survive")
const oddExtras = sandbox.parseStats(JSON.stringify({
  ec: { mode: 2, oc: { core: -9999, mem: "x" } },
  battery: { capacity: 300, health: -1 },
  display: { temperature: 99999 }
}))
check(oddExtras.ec.oc === null, "impossible GPU offsets are dropped")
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

// The bridge's rails: it reports why the controller stopped and whether the
// owner turned lighting off, and the panel shows that reason verbatim, so both
// fields have to come through. Only a real string and a real boolean count.
const rails = sandbox.parseStats(JSON.stringify({
  ec: { mode: 2, lighting: {
    zones: [],
    blocked: "OSError: no vendor HID node found",
    disabled: true
  } }
}))
check(rails.ec.lighting.blocked === "OSError: no vendor HID node found",
  "the blocked reason survives")
check(rails.ec.lighting.disabled === true, "the disabled marker survives")
check(rails.ec.lighting.zones.length === 0, "no zones read means none invented")
const noRails = sandbox.parseStats(JSON.stringify({
  ec: { lighting: { blocked: 5, disabled: "yes" } }
}))
check(noRails.ec.lighting.blocked === "", "a non-string blocked reason is dropped")
check(noRails.ec.lighting.disabled === false, "a truthy non-boolean does not disable")
const markupRails = sandbox.parseStats(JSON.stringify({
  ec: { lighting: { blocked: "<b>hidraw</b>", disabled: 1 } }
}))
check(markupRails.ec.lighting.blocked === "bhidraw/b", "markup is stripped from the reason")
check(markupRails.ec.lighting.disabled === false, "only the boolean true disables lighting")

// Disk and network: rates come from kernel counter deltas, the root usage from
// df, and the interface name out of the machine like the GPU name. All of it
// is a number or null, never a plausible-looking figure invented from junk.
const io = sandbox.parseStats(JSON.stringify({
  disk: { readMb: 12.5, writeMb: 3.2, usage: 16, usedGb: 142.7, totalGb: 929.5 },
  net: { rxKb: 512.4, txKb: 18.1, iface: "wlp0s20f3" }
}))
check(io.disk !== null && io.disk.readMb === 12.5 && io.disk.writeMb === 3.2, "disk rates survive")
check(io.disk.usage === 16 && io.disk.usedGb === 142.7 && io.disk.totalGb === 929.5,
  "disk space figures survive")
check(io.net !== null && io.net.rxKb === 512.4 && io.net.txKb === 18.1, "network rates survive")
check(io.net.iface === "wlp0s20f3", "an interface name survives")

const oddIo = sandbox.parseStats(JSON.stringify({
  disk: { readMb: 1e9, writeMb: -1, usage: 400, usedGb: -5, totalGb: 1e9 },
  net: { rxKb: -1, txKb: 1e12, iface: "enp0s31f6" }
}))
check(oddIo.disk.readMb === null && oddIo.disk.writeMb === null,
  "impossible disk rates become null")
check(oddIo.disk.usage === null && oddIo.disk.usedGb === null && oddIo.disk.totalGb === null,
  "impossible disk sizes become null")
check(oddIo.net.rxKb === null && oddIo.net.txKb === null,
  "impossible network rates become null")
check(oddIo.net.iface === "enp0s31f6", "a good interface survives bad neighbouring figures")

const hostileIface = sandbox.parseStats(JSON.stringify({
  net: { rxKb: 1, txKb: 2, iface: "<img src=\"x\"> wlan0" }
}))
check(!/[<>&"\\]/.test(hostileIface.net.iface), "markup is stripped from the interface name")
check(hostileIface.net.iface === "img src=x wlan0", "the interface keeps its text")
const longIface = sandbox.parseStats(JSON.stringify({ net: { iface: "e".repeat(80) } }))
check(longIface.net.iface.length === 24, "the interface name is capped")

const partialIo = sandbox.parseStats(JSON.stringify({ disk: { usage: 50 } }))
check(partialIo.disk.readMb === null && partialIo.disk.writeMb === null,
  "an unread disk rate is null, not a number")
check(partialIo.disk.usage === 50, "a lone disk usage still survives")
check(partialIo.disk.drives.length === 0 && partialIo.disk.mounts.length === 0,
  "a disk block with no lists yields empty ones, not null")
const noIo = sandbox.parseStats(JSON.stringify({ cpu: { usage: 5 } }))
check(!("disk" in noIo) && !("net" in noIo), "a missing block leaves no disk or net object")
const nullIo = sandbox.parseStats(JSON.stringify({ disk: null, net: "x" }))
check(!("disk" in nullIo) && !("net" in nullIo), "a non-object block is not mistaken for one")

// ------------------------------------------------- disk page: drives/mounts

const disks = sandbox.parseStats(JSON.stringify({
  disk: {
    readMb: 12.5, writeMb: 3.2, usage: 16, usedGb: 142.7, totalGb: 929.5,
    drives: [
      { name: "nvme0n1", readMb: 12.5, writeMb: 3.2, sizeGb: 931.5 },
      { name: "<b>nvme1n1</b>", readMb: null, writeMb: "x", sizeGb: 953.8 },
      { name: "sda", readMb: 0.1, writeMb: 0.2, sizeGb: -5 },
      { name: "", readMb: 1, writeMb: 1, sizeGb: 1 },
      { name: "sdb", readMb: 1, writeMb: 1, sizeGb: 1 },
      { name: "sdc", readMb: 1, writeMb: 1, sizeGb: 1 }
    ],
    mounts: [
      { mount: "/", device: "/dev/mapper/root", fstype: "btrfs", usage: 16, usedGb: 142.7, totalGb: 929.5 },
      { mount: "/run/media/zsh/\u672c\u5730\u78c1\u76d8", device: "/dev/nvme1n1p1", fstype: "ntfs3", usage: 46, usedGb: 430.4, totalGb: 953.9 },
      { mount: "/boot", device: "<i>/dev/nvme0n1p1</i>", fstype: "vfat", usage: 500, usedGb: -1, totalGb: "x" },
      { mount: "/home", device: "/dev/mapper/root", fstype: "btrfs", usage: 16, usedGb: 1, totalGb: 2 },
      { mount: "/var", device: "/dev/sdz1", fstype: "ext4", usage: 1, usedGb: 1, totalGb: 2 },
      { mount: "", device: "/dev/sdy1", fstype: "ext4", usage: 1, usedGb: 1, totalGb: 2 },
      { mount: "/x", device: "/dev/sdx1", fstype: "ext4", usage: 1, usedGb: 1, totalGb: 2 }
    ]
  }
}))
check(disks.disk.drives.length === 4, "the drive list is capped at four")
check(disks.disk.drives[0].name === "nvme0n1" && disks.disk.drives[0].readMb === 12.5,
  "a drive keeps its name and rate")
check(disks.disk.drives[0].sizeGb === 931.5, "a drive keeps its size")
check(disks.disk.drives[1].name === "bnvme1n1/b", "markup is stripped from a drive name")
check(disks.disk.drives[1].readMb === null && disks.disk.drives[1].writeMb === null,
  "an unread drive rate is null, not a number")
check(disks.disk.drives[2].sizeGb === null, "an impossible drive size is null")
check(disks.disk.drives[3].name === "sdb", "a nameless drive row is dropped, not the next one")
check(disks.disk.mounts.length === 4, "the mount list is capped at four")
check(disks.disk.mounts[0].mount === "/" && disks.disk.mounts[0].fstype === "btrfs",
  "the root filesystem survives")
check(disks.disk.mounts[1].mount === "/run/media/zsh/\u672c\u5730\u78c1\u76d8",
  "a non-ASCII mount point survives")
check(disks.disk.mounts[1].fstype === "ntfs3", "a mount keeps its filesystem type")
check(disks.disk.mounts[2].device === "i/dev/nvme0n1p1/i", "markup is stripped from a device")
check(disks.disk.mounts[2].usage === null && disks.disk.mounts[2].usedGb === null &&
  disks.disk.mounts[2].totalGb === null, "impossible filesystem figures become null")
const junkLists = sandbox.parseStats(JSON.stringify({ disk: { drives: "x", mounts: 5 } }))
check(junkLists.disk.drives.length === 0 && junkLists.disk.mounts.length === 0,
  "a non-array list yields an empty one")

// ------------------------------------------------- memory page: the extras

const memX = sandbox.parseStats(JSON.stringify({
  memory: {
    usage: 25.1, usedGb: 7.8, totalGb: 31.1, availableGb: 23.3,
    cachedGb: 9.4, buffersGb: 0.2, swapTotalGb: 0, swapUsedGb: 0, swapUsage: 0
  }
}))
check(memX.memory.usage === 25.1 && memX.memory.usedGb === 7.8 && memX.memory.totalGb === 31.1,
  "the three old memory figures are unchanged")
check(memX.memory.availableGb === 23.3 && memX.memory.cachedGb === 9.4 &&
  memX.memory.buffersGb === 0.2, "the memory extras survive")
check(memX.memory.swapTotalGb === 0 && memX.memory.swapUsedGb === 0 && memX.memory.swapUsage === 0,
  "a machine with no swap reports zeros, not null")
const memOdd = sandbox.parseStats(JSON.stringify({
  memory: { usage: 30, availableGb: -1, cachedGb: "x", buffersGb: 1e9, swapTotalGb: -5, swapUsedGb: 1e9, swapUsage: 400 }
}))
check(memOdd.memory.availableGb === null && memOdd.memory.cachedGb === null &&
  memOdd.memory.buffersGb === null, "impossible memory extras become null")
check(memOdd.memory.swapTotalGb === null && memOdd.memory.swapUsedGb === null &&
  memOdd.memory.swapUsage === null, "impossible swap figures become null")

// --------------------------------------------------- process page: procs

const procs = sandbox.parseStats(JSON.stringify({
  cpu: { cores: 32 },
  procs: [
    { pid: 12, name: "firefox", cpu: 23.4, gpu: 45.5, memMb: 812.3, memPct: 2.6 },
    { pid: 34, name: "<img src=x>bash", cpu: 140.5, memMb: 4.1, memPct: 0.1 },
    { pid: 0, name: "zero", cpu: 1, memMb: 1, memPct: 1 },
    { pid: 4194305, name: "huge", cpu: 1, memMb: 1, memPct: 1 },
    { pid: 1.5, name: "half", cpu: 1, memMb: 1, memPct: 1 },
    { pid: "56", name: "quoted", cpu: "x", memMb: -1, memPct: 400 }
  ]
}))
check(procs.procs.length === 3, "pids that cannot exist are dropped")
check(procs.procs[0].pid === 34 && procs.procs[0].cpu === 140.5,
  "procs are sorted by instantaneous CPU, descending")
check(procs.procs[0].name === "img src=xbash", "markup is stripped from a process name")
check(procs.procs[1].pid === 12 && procs.procs[1].memMb === 812.3, "a process keeps its figures")
check(procs.procs[1].gpu === 45.5, "a per-process GPU figure survives")
const quoted = procs.procs[2]
check(procs.procs[0].gpu === null && quoted.gpu === null,
  "a process the driver does not list has no GPU figure")
check(quoted.pid === 56 && quoted.cpu === null && quoted.memMb === null && quoted.memPct === null,
  "impossible process figures become null")

const manyProcs = []
for (var pi = 0; pi < 40; pi++) manyProcs.push({ pid: 1000 + pi, name: "p" + pi, cpu: pi, memMb: 1, memPct: 0.1 })
const cappedProcs = sandbox.parseStats(JSON.stringify({ cpu: { cores: 1 }, procs: manyProcs }))
check(cappedProcs.procs.length === 40, "the process list carries every process")
check(cappedProcs.procs[0].cpu === 39, "the busiest of a long list comes first")
check(cappedProcs.procs[0].name === "p39", "the rows keep their own names")
const wild = sandbox.parseStats(JSON.stringify({ cpu: { cores: 1 }, procs: [{ pid: 9, name: "x", cpu: 100000, memMb: 1, memPct: 1 }] }))
check(wild.procs[0].cpu === null, "a CPU figure above the core count is dropped")
check(noIo.procs.length === 0 && sandbox.parseStats("{}").procs.length === 0,
  "a payload without a process list yields an empty one")

check(sandbox.fraction(50, 100) === 0.5, "fraction is value over max")
check(sandbox.fraction(null, 100) === 0, "a missing figure fills nothing")
check(sandbox.level(95, 80, 90) === 2 && sandbox.level(85, 80, 90) === 1 && sandbox.level(50, 80, 90) === 0,
  "levels map to cool, warm, hot")

console.log("model test ok")