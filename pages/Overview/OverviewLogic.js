// Page-local derived state for the Overview page. Everything here is computed
// from the page's own probe reading (`stats`); nothing reaches back into a
// global store. The panel and its translation object are arguments so no
// helper has hidden QML scope dependencies.

// Charts only need recent history: one sample per physical drive (read, write)
// and one per interface (download, upload), capped at this many samples.
var HISTORY_CAP = 60

// Fold a fresh reading into the page's per-drive and per-interface histories.
// Returns a fresh { io, net } pair of maps keyed by name; reassign the maps on
// the page root so bindings update.
function updateHistories(stats, ioHistory, netHistory) {
  var io = {}
  for (var oldDrive in ioHistory) io[oldDrive] = ioHistory[oldDrive]
  var drives = stats && stats.disk && Array.isArray(stats.disk.drives) ? stats.disk.drives : []
  for (var d = 0; d < drives.length; d++) {
    if (!drives[d] || !drives[d].name) continue
    var driveSamples = (io[drives[d].name] || []).slice()
    driveSamples.push([drives[d].readMb || 0, drives[d].writeMb || 0])
    while (driveSamples.length > HISTORY_CAP) driveSamples.shift()
    io[drives[d].name] = driveSamples
  }

  var net = {}
  for (var oldIface in netHistory) net[oldIface] = netHistory[oldIface]
  var ifaces = stats && stats.net && Array.isArray(stats.net.interfaces) ? stats.net.interfaces : []
  for (var n = 0; n < ifaces.length; n++) {
    if (!ifaces[n] || !ifaces[n].name) continue
    var netSamples = (net[ifaces[n].name] || []).slice()
    netSamples.push([ifaces[n].rxKb || 0, ifaces[n].txKb || 0])
    while (netSamples.length > HISTORY_CAP) netSamples.shift()
    net[ifaces[n].name] = netSamples
  }

  return { io: io, net: net }
}

// The mounted filesystem of a physical drive: the mount on that drive with the
// largest total, or null when the drive has none.
function mountForDrive(stats, name) {
  var mounts = stats && stats.disk && stats.disk.mounts ? stats.disk.mounts : []
  var best = null
  for (var i = 0; i < mounts.length; i++) {
    var mount = mounts[i]
    if (!mount || mount.drive !== name) continue
    if (best === null || (mount.totalGb || 0) > (best.totalGb || 0)) best = mount
  }
  return best
}
