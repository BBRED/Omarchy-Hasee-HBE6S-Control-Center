// Page-local derived state for the Ports page.
//
// Everything here reads the page's own probe sample (`stats.ports`, the
// sockets the machine reports) and the panel's user-editable port map;
// nothing reaches back into the panel's collector. The shapes mirror what
// `lib/Ports.qml` and the panel compute, so the page draws exactly what it
// did before, now from its own sample.
//
// Whether anything is plugged into a port-map entry, whatever its kind.
function entryConnected(ports, entry) {
  if (!entry) return false
  if (entry.headset) {
    for (var i = 0; i < ports.length; i++)
      if (ports[i].kind === "headset") return ports[i].state === "connected"
    return false
  }
  if (entry.usb && entry.usb !== "") return socketDevices(ports, entry.usb).length > 0
  if (entry.display && entry.display !== "") {
    for (var j = 0; j < ports.length; j++)
      if (ports[j].kind === "display" && ports[j].name === entry.display)
        return ports[j].state === "connected"
    return false
  }
  if (entry.ethernet && entry.ethernet !== "") {
    for (var k = 0; k < ports.length; k++)
      if (ports[k].kind === "ethernet" && ports[k].name === entry.ethernet)
        return ports[k].state === "connected"
    return false
  }
  return false
}

// The USB devices on a socket, from this sample.
function socketDevices(ports, socket) {
  var out = []
  if (!socket || socket === "" || !Array.isArray(ports)) return out
  for (var i = 0; i < ports.length; i++) {
    var p = ports[i]
    if (p.kind === "usb" && p.socket === socket) out.push(p)
  }
  return out
}

// The chassis regions, in the order the page draws them.
function regions() {
  return ["left", "right", "rear"]
}

// The port-map entries of one region.
function regionPorts(portMap, region) {
  var list = portMap ? portMap[region] : null
  return Array.isArray(list) ? list : []
}

// One region's rows: the entries with something on them keep their own
// rows; the empty ones collapse into a single summary line, so a chassis
// with many unused sockets does not fill the card with "not connected".
// Each item is { entry, devices }.
function regionRows(ports, portMap, region) {
  var list = regionPorts(portMap, region)
  var kept = []
  var emptyNames = []
  for (var i = 0; i < list.length; i++) {
    var e = list[i]
    var devices = e.usb && e.usb !== "" ? socketDevices(ports, e.usb) : []
    if (devices.length > 0 || entryConnected(ports, e))
      kept.push({ entry: e, devices: devices })
    else if ((e.label || "") !== "USB")
      // A bare "USB" entry adds nothing to the summary; it appears as its
      // own row the moment something is plugged into it.
      emptyNames.push(e.label || e.usb || e.display || e.ethernet || "")
  }
  return { kept: kept, emptyNames: emptyNames }
}

// Connected sockets that are not in the map: a device in a port nobody has
// recorded yet still shows, instead of vanishing from the page.
function unmappedSockets(ports, portMap) {
  var names = {}
  for (var r in portMap) {
    var list = portMap[r]
    if (!Array.isArray(list)) continue
    for (var i = 0; i < list.length; i++) {
      var e = list[i]
      if (e && e.usb) names[e.usb] = true
    }
  }

  var seen = {}
  if (Array.isArray(ports)) {
    for (var j = 0; j < ports.length; j++) {
      var p = ports[j]
      if (p.kind === "usb" && p.socket !== "") seen[p.socket] = true
    }
  }
  var connected = []
  for (var k in seen) connected.push(k)
  connected.sort()

  var out = []
  for (var n = 0; n < connected.length; n++) {
    if (!names[connected[n]]) out.push(connected[n])
  }
  return out
}
