// Page-local derived state for the CPU page. Reads the page's own probe
// output (`stats`), not the panel's shared store.
//
// `panel` stays panel-level: formatting helpers (numbered, percent, watts)
// remain pp.* — the data below comes from the page's probe.

// Per-logical-CPU usage, 0..100 each; the chart uses one bar per entry.
// Empty until the probe has read at least one sample.
function perCore(stats) {
  var cpu = stats ? stats.cpu : null
  return cpu && Array.isArray(cpu.perCore) ? cpu.perCore : []
}

// Append one load-average sample [1m, 5m, 15m] to the rolling history the
// load chart draws; the chart itself only ever reads this array. Keeps the
// last 60 polls. Returns the (possibly same) array so a no-op sample never
// dirties a binding.
function appendLoadSample(history, stats) {
  var load = stats && stats.cpu ? stats.cpu.load : null
  if (!Array.isArray(load) || load.length !== 3 || typeof load[0] !== "number")
    return history
  var next = history.slice()
  next.push([load[0], load[1], load[2]])
  while (next.length > 60) next.shift()
  return next
}

// Latest 1-minute load from the rolling history.
function load1(history) {
  return history.length > 0 && typeof history[history.length - 1][0] === "number"
    ? history[history.length - 1][0] : 0
}
