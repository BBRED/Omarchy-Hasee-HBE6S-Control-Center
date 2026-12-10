// Page-local derived state for the Disk page: drive IO history and mount
// lookups built from the page's own probe readings.
//
// The charts read history that survives delegate rebuilds, so the sample maps
// live on the page root and are replaced (never mutated) on every reading.
// One sample per physical drive: [readMb, writeMb].

// Largest mount belonging to a drive, mirroring the panel's own lookup but
// reading from the page's probe stats instead of panel state.
function mountForDrive(stats, name) {
  var disk = stats && stats.disk ? stats.disk : null
  var mounts = disk && disk.mounts ? disk.mounts : []
  var best = null
  for (var i = 0; i < mounts.length; i++) {
    var mount = mounts[i]
    if (!mount || mount.drive !== name) continue
    if (best === null || (mount.totalGb || 0) > (best.totalGb || 0)) best = mount
  }
  return best
}

// Append one sample per drive and reassign the map so bindings update.
// Existing entries for drives that did not appear in this reading are kept.
function appendIoHistory(historyMap, drives) {
  var ioMap = {}
  for (var oldDrive in historyMap) ioMap[oldDrive] = historyMap[oldDrive]
  for (var d = 0; d < drives.length; d++) {
    if (!drives[d] || !drives[d].name) continue
    var driveSamples = (ioMap[drives[d].name] || []).slice()
    driveSamples.push([drives[d].readMb || 0, drives[d].writeMb || 0])
    while (driveSamples.length > 60) driveSamples.shift()
    ioMap[drives[d].name] = driveSamples
  }
  return ioMap
}

// History for one drive; an unknown drive gets an empty series.
function ioHistory(historyMap, name) {
  return (historyMap && historyMap[name]) || []
}
