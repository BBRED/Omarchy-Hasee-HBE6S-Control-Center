// Page-local derived state for the keyboard page. Reads the page's own probe
// output (`stats`), not the panel's shared store.
//
// `override` is the panel's override latch (`kbdledOverride` /
// `winlockOverride`): while it is set the panel's last write wins, and the
// panel clears it as soon as a fresh read matches, so the page falls back to
// the probe's reading automatically.

function lighting(stats) {
  return stats && stats.ec ? stats.ec.lighting : null
}

// The zones the controller answered for, minus the one reserved zone the
// panel does not offer (zone 3).
function lightZones(stats) {
  var light = lighting(stats)
  return light ? light.zones.filter(function(zone) { return zone.zone !== 3 }) : []
}

function kbdledState(stats, override) {
  if (override !== null && override !== undefined && override >= 0) return override
  var light = lighting(stats)
  return light && light.kbdled !== null ? light.kbdled : 1
}

function winlockState(stats, override) {
  if (override !== null && override !== undefined && override >= 0) return override
  var light = lighting(stats)
  return light && light.winlock !== null ? light.winlock : 0
}
