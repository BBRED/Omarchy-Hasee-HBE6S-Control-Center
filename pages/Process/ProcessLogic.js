// Page-local derived state for the process page: the search filter and
// column sort over one sysstat "procs" slice, then the flat-or-grouped
// row list the table draws. Pure functions on plain JS arrays; nothing
// here touches QML objects.

// Filter the raw process list by the search box (name, PID and port all
// match the same query), then order it by the active column. Returns a
// new array; the source list is never mutated.
function visibleRows(source, procQuery, sortKey, sortAsc, sorters) {
  var rows = source.slice()
  // Name, PID and listening port all match the same query, so
  // "chrome", a bare PID and a port number are one search box.
  var query = procQuery.trim().toLowerCase()
  if (query !== "") {
    rows = rows.filter(function(p) {
      return p.name.toLowerCase().indexOf(query) !== -1
        || String(p.pid).indexOf(query) !== -1
        || String(p.ports).toLowerCase().indexOf(query) !== -1
    })
  }
  var fn = sorters[sortKey]
  if (fn) {
    rows.sort(function(a, b) {
      var x = fn(a), y = fn(b)
      if (x === y) return 0
      var r = x < y ? -1 : 1
      return sortAsc ? r : -r
    })
  }
  return rows
}

// Shape the sorted rows for the table: either flat, or grouped by name
// (same-name processes collapse into one row whose figures are the sums
// of the group) with the members of each expanded group appended after it.
function displayRows(sourceRows, grouped, expanded) {
  var rows = sourceRows
  var out = []
  if (!grouped) {
    for (var i = 0; i < rows.length; i++) {
      var p = rows[i]
      out.push({ key: "p" + p.pid, isGroup: false, count: 1, pid: p.pid,
        name: p.name, cpu: p.cpu, gpu: p.gpu, igpu: p.igpu === true, memMb: p.memMb,
        ports: p.ports, netUpKb: p.netUpKb, netDownKb: p.netDownKb })
    }
    return out
  }
  var order = []
  var groups = {}
  for (var j = 0; j < rows.length; j++) {
    var q = rows[j]
    var g = groups[q.name]
    if (!g) {
      g = groups[q.name] = { key: "g:" + q.name, isGroup: true, count: 0,
        pid: -1, name: q.name, cpu: null, gpu: null, igpu: false, memMb: null,
        ports: [], netUpKb: null, netDownKb: null }
      order.push(g)
    }
    g.count += 1
    if (q.cpu !== null) g.cpu = (g.cpu === null ? 0 : g.cpu) + q.cpu
    if (q.gpu !== null) g.gpu = (g.gpu === null ? 0 : g.gpu) + q.gpu
    if (q.igpu === true) g.igpu = true
    if (q.memMb !== null) g.memMb = (g.memMb === null ? 0 : g.memMb) + q.memMb
    if (q.netUpKb !== null) g.netUpKb = (g.netUpKb === null ? 0 : g.netUpKb) + q.netUpKb
    if (q.netDownKb !== null) g.netDownKb = (g.netDownKb === null ? 0 : g.netDownKb) + q.netDownKb
    if (q.ports !== "") {
      var parts = q.ports.split(" ")
      for (var s = 0; s < parts.length; s++)
        if (parts[s] !== "" && g.ports.indexOf(parts[s]) === -1) g.ports.push(parts[s])
    }
  }
  for (var k = 0; k < order.length; k++) {
    var grp = order[k]
    grp.ports = grp.ports.join(" ")
    out.push(grp)
    if (expanded[grp.name]) {
      for (var m = 0; m < rows.length; m++) {
        var c = rows[m]
        if (c.name !== grp.name) continue
        out.push({ key: "p" + c.pid, isGroup: false, count: 1, pid: c.pid,
          name: c.name, cpu: c.cpu, gpu: c.gpu, igpu: c.igpu === true, memMb: c.memMb,
          ports: c.ports, netUpKb: c.netUpKb, netDownKb: c.netDownKb })
      }
    }
  }
  return out
}
