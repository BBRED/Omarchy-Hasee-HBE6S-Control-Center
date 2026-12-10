// Page-local derived state for the Network page: interface rate history
// built from the page's own probe readings.
//
// The charts read history that survives delegate rebuilds, so the sample map
// lives on the page root and is replaced (never mutated) on every reading.
// One sample per interface: [downloadKb, uploadKb].

// Append one sample per interface and reassign the map so bindings update.
// Existing entries for interfaces that did not appear in this reading are kept.
function appendRateHistory(historyMap, ifaces) {
  var netMap = {}
  for (var oldIface in historyMap) netMap[oldIface] = historyMap[oldIface]
  for (var n = 0; n < ifaces.length; n++) {
    if (!ifaces[n] || !ifaces[n].name) continue
    var netSamples = (netMap[ifaces[n].name] || []).slice()
    netSamples.push([ifaces[n].rxKb || 0, ifaces[n].txKb || 0])
    while (netSamples.length > 60) netSamples.shift()
    netMap[ifaces[n].name] = netSamples
  }
  return netMap
}

// History for one interface; an unknown interface gets an empty series.
function rateHistory(historyMap, name) {
  return (historyMap && historyMap[name]) || []
}
