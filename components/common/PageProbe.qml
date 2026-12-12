import QtQuick
import Quickshell
import Quickshell.Io
import "../../Model.js" as Model

//! A page-owned collector around `service/sysstat`.
//!
//! Every page owns the slice of the machine it draws. The page sets `groups`
//! to the probe groups it needs and binds `active` to its own visibility, so a
//! hidden page never runs a collector and a page with the panel closed never
//! samples at all.
//!
//! The page keeps its own derived state (histories, merged rows, summaries)
//! next to this probe, in `Logic.js` or on the page root; nothing reaches back
//! into a global store.
Item {
  id: root

  // sysstat groups to leave in, e.g. ["cpu", "fan"]. Everything else is
  // skipped, so a page never pays for what it does not draw.
  property var groups: []

  // Bind this to the page's own visibility and the panel's open state.
  property bool active: false

  // Seconds between reads. The page owns the cadence: a process table can
  // refresh faster than a battery page.
  property int intervalSec: 3

  // The latest parsed reading. Null until the first successful read.
  property var stats: null

  // The latest unparsed helper output, for a page that needs its own model.
  property string raw: ""

  // Only a page that has never read anything admits failure; a failed later
  // poll keeps the last good reading on screen.
  property bool readFailed: false
  property bool sampled: false
  // A read asked for while one is still running is served as soon as the
  // running one exits, instead of being dropped.
  property bool queued: false

  readonly property string scriptPath: decodePath(Qt.resolvedUrl("../../service/sysstat"))
  readonly property string skip: {
    var all = ["cpu", "gpu", "igpu", "fan", "memory", "disk", "net", "battery", "display", "ec", "procs", "ports"]
    var skip = []
    for (var i = 0; i < all.length; i++)
      if (groups.indexOf(all[i]) === -1) skip.push(all[i])
    return skip.join(",")
  }

  onActiveChanged: {
    timer.restart()
    if (active) Qt.callLater(refresh)
  }

  onIntervalSecChanged: timer.restart()

  function refresh() {
    if (!active) return
    refreshNow()
  }

  // Read once on demand, even while the page is not visible: the panel's r
  // shortcut and a bar right-click ask the open page to re-read immediately,
  // and the active-page guard above would otherwise swallow that request.
  function refreshNow() {
    if (probe.running) {
      queued = true
      return
    }
    queued = false
    probe.command = skip.length > 0
      ? ["timeout", "-k", "1", "3", scriptPath, "--skip", skip]
      : ["timeout", "-k", "1", "3", scriptPath]
    probe.running = true
  }

  function decodePath(url) {
    var s = String(url)
    return s.replace(/^file:\/\//, "").replace(/\?.*$/, "")
  }

  Timer {
    id: timer
    interval: root.intervalSec * 1000
    running: root.active
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Process {
    id: probe
    clearEnvironment: true
    environment: ({
      "PATH": "/usr/bin:/bin",
      "XDG_RUNTIME_DIR": Quickshell.env("XDG_RUNTIME_DIR") || ""
    })
    stdout: StdioCollector {
      id: probeOut
      waitForEnd: true
    }
    onExited: function(exitCode) {
      if (root.queued) {
        root.queued = false
        root.refresh()
      }
      if (exitCode !== 0) {
        if (!root.sampled) root.readFailed = true
        return
      }
      var parsed = Model.parseStats(probeOut.text || "")
      if (!parsed) {
        if (!root.sampled) root.readFailed = true
        return
      }
      root.raw = String(probeOut.text || "")
      root.stats = parsed
      root.sampled = true
      root.readFailed = false
    }
  }
}
