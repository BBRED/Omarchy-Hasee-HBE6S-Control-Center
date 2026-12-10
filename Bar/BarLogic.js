.pragma library

// Bar-local derived state for the control-center bar mark.
//
// Everything here mirrors what Panel.qml derives for the mark: the probe
// groups the bar's readout actually draws (its own switches only, never the
// panel pages) and the per-group "shown" flags that decide which chips take
// space in the bar. A figure the machine cannot report takes its chip with
// it, so a missing reading never draws as zero.

// Settings lookup with the same defaults the panel uses. `settings` is the
// widget's inline settings object; a missing key falls back to `fallback`.
function setting(settings, name, fallback) {
  if (settings && settings[name] !== undefined) return settings[name]
  return fallback
}

// The bar's switches, resolved from the widget's settings object.
function switches(settings) {
  return {
    barCpu: setting(settings, "barShowCpu", true) !== false,
    barCpuTemp: setting(settings, "barShowCpuTemp", true) !== false,
    barGpu: setting(settings, "barShowGpu", true) !== false,
    barGpuTemp: setting(settings, "barShowGpuTemp", true) !== false,
    barFan: setting(settings, "barShowFan", true) !== false,
    barMemory: setting(settings, "barShowMemory", true) !== false,
    barNetwork: setting(settings, "barShowNetwork", true) !== false
  }
}

// What the bar's readout actually shows, switch by switch. With every switch
// off this is empty and a poll reads nothing at all. Same groups and order
// as Panel.qml's barProbeGroups.
function probeGroups(sw) {
  var groups = []
  if (sw.barCpu || sw.barCpuTemp) groups.push("cpu")
  if (sw.barGpu || sw.barGpuTemp) groups.push("gpu")
  if (sw.barFan) groups.push("fan")
  if (sw.barMemory) groups.push("memory")
  if (sw.barNetwork) groups.push("net")
  return groups
}

// Every "shown" flag the mark layout binds to, computed from one sample.
// A group's flag is false unless its switch is on AND the sample carries the
// figure, so the two groups stay together instead of showing a lone glyph.
function markState(stats, sw) {
  sw = sw || {}
  var cpu = stats && stats.cpu ? stats.cpu : null
  var gpu = stats && stats.gpu ? stats.gpu : null
  var fan = stats && stats.fan ? stats.fan : null
  var memory = stats && stats.memory ? stats.memory : null
  var net = stats && stats.net ? stats.net : null

  var cpuUsageShown = sw.barCpu && cpu !== null && cpu.usage !== null
  var cpuTempShown = sw.barCpuTemp && cpu !== null && cpu.temp !== null
  var gpuUsageShown = sw.barGpu && gpu !== null && gpu.usage !== null
  var gpuTempShown = sw.barGpuTemp && gpu !== null && gpu.temp !== null
  var fanShown = sw.barFan && fan !== null && typeof fan.rpm === "number"
  var memoryShown = sw.barMemory && memory !== null && memory.usage !== null
  var netShown = sw.barNetwork && net !== null
    && (net.rxKb !== null || net.txKb !== null)

  return {
    cpu: cpu,
    gpu: gpu,
    fan: fan,
    memory: memory,
    net: net,
    cpuUsageShown: cpuUsageShown,
    cpuTempShown: cpuTempShown,
    cpuGroupShown: cpuUsageShown || cpuTempShown,
    gpuUsageShown: gpuUsageShown,
    gpuTempShown: gpuTempShown,
    gpuGroupShown: gpuUsageShown || gpuTempShown,
    fanShown: fanShown,
    memoryShown: memoryShown,
    netShown: netShown,
    markShown: cpuGroupShownOf(cpuUsageShown, cpuTempShown)
      || gpuGroupShownOf(gpuUsageShown, gpuTempShown)
      || fanShown || memoryShown || netShown
  }
}

function cpuGroupShownOf(cpuUsageShown, cpuTempShown) { return cpuUsageShown || cpuTempShown }

function gpuGroupShownOf(gpuUsageShown, gpuTempShown) { return gpuUsageShown || gpuTempShown }
