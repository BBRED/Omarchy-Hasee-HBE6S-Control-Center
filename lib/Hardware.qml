import QtQuick
import Quickshell.Io

// EC, display, process-kill and keyboard-light actions. The worker Process
// objects live beside the actions so their queues cannot be split by accident.
Item {
  id: hardwareRoot
  property var panel
  width: 0
  height: 0

  property var killQueue: []
  property var ecQueue: []
  property var pendingLight: null
  property int burstLeft: 0

  function setLight(effect, brightness, r, g, b) {
    var over = {}
    var cur = panel.lightCurrent || {}
    over.effect = effect
    over.brightness = brightness
    over.r = r; over.g = g; over.b = b
    over.speed = typeof cur.speed === "number" ? cur.speed : 3
    over.zone = panel.lightZone
    var next = Object.assign({}, panel.lightOverrides)
    next[panel.lightZone] = over
    panel.lightOverrides = next
    sendLight(["bash", panel.lightSetPath, String(panel.lightZone), String(effect),
      String(brightness), String(r), String(g), String(b), "3"])
    refreshBurst()
  }

  function lightOff() {
    // The off click must flip the button at once, and the override must match
    // what the bridge will publish (brightness 0, colours kept) so it clears
    // on confirmation instead of sticking forever.
    var cur = panel.lightCurrent || {}
    var over = {}
    over.effect = typeof cur.effect === "number" ? cur.effect : 0
    over.brightness = 0
    over.speed = typeof cur.speed === "number" ? cur.speed : 3
    over.orientation = typeof cur.orientation === "number" ? cur.orientation : 0
    over.r = typeof cur.r === "number" ? cur.r : 255
    over.g = typeof cur.g === "number" ? cur.g : 186
    over.b = typeof cur.b === "number" ? cur.b : 0
    over.zone = panel.lightZone
    var next = Object.assign({}, panel.lightOverrides)
    next[panel.lightZone] = over
    panel.lightOverrides = next
    sendLight(["bash", panel.lightSetPath, "off", String(panel.lightZone)])
    refreshBurst()
  }

  function lightOn() {
    var cur = panel.lightCurrent || {}
    var effect = typeof cur.effect === "number" ? cur.effect : 0
    var brightness = typeof cur.brightness === "number" && cur.brightness > 0
      ? cur.brightness : 128
    var r = typeof cur.r === "number" ? cur.r : 255
    var g = typeof cur.g === "number" ? cur.g : 186
    var b = typeof cur.b === "number" ? cur.b : 0
    var over = {}
    over.effect = effect
    over.brightness = brightness
    over.speed = typeof cur.speed === "number" ? cur.speed : 3
    over.orientation = typeof cur.orientation === "number" ? cur.orientation : 0
    over.r = r
    over.g = g
    over.b = b
    over.zone = panel.lightZone
    var next = Object.assign({}, panel.lightOverrides)
    next[panel.lightZone] = over
    panel.lightOverrides = next
    sendLight(["bash", panel.lightSetPath, String(panel.lightZone), String(effect),
      String(brightness), String(r), String(g), String(b), "3"])
    refreshBurst()
  }

  function toggleLight() {
    if (panel.lightCurrent && panel.lightCurrent.brightness > 0)
      lightOff()
    else
      lightOn()
  }

  function runKill(entry) {
    killProc.command = entry.force
      ? ["bash", panel.procKillPath, "--force", String(entry.pid)]
      : ["bash", panel.procKillPath, String(entry.pid)]
    killProc.running = true
  }

  function killProcess(pid, force) {
    if (!pid || pid <= 1) return
    var entry = { pid: pid, force: force === true }
    if (killProc.running) { killQueue.push(entry); return }
    runKill(entry)
  }

  function setDisplayMode(mode) {
    panel.displayModeOverride = mode
    displayProc.command = ["bash", panel.displayModePath, mode]
    displayProc.running = true
  }

  function screenOff() {
    let p = screenOffProc
    if (p.running) return
    // Hyprland 0.56's Lua API: dpms is a dispatcher object, so it has to go
    // through hl.dispatch with {state=...}. "hyprctl dispatch dpms off" is a
    // syntax error there and quietly does nothing.
    p.command = ["hyprctl", "eval", "hl.dispatch(hl.dsp.dpms{action=\"off\"})"]
    p.running = true
  }

  function drainEcCommand() {
    if (ecCmdProc.running || hardwareRoot.ecQueue.length === 0) return
    ecCmdProc.command = ["bash", panel.ecCommandPath, hardwareRoot.ecQueue.shift()]
    ecCmdProc.running = true
    refreshBurst()
  }

  function sendEcCommand(name) {
    hardwareRoot.ecQueue.push(name)
    drainEcCommand()
  }

  function setThermalMode(mode) {
    if (!panel.ecWritable) return
    if (mode === 3 && panel.ec && panel.ec.power !== 3) return
    panel.ecOverride.mode = mode
    sendEcCommand("mode-" + mode)
  }

  function toggleFanFull() {
    if (!panel.ec) return
    var turningOn = !panel.ec.fanfull
    panel.ecOverride.fanfull = turningOn
    sendEcCommand(turningOn ? "fanfull-on" : "fanfull-off")
  }

  function manageFanReader(uninstall) {
    if (readerProc.running) return
    var path = "'" + panel.installerPath.replace(/'/g, "'\\''") + "'"
    readerProc.command = [
      "omarchy-launch-floating-terminal-with-presentation",
      "sudo bash " + path + (uninstall ? " --uninstall" : "")
    ]
    readerProc.running = true
  }

  function sendLight(args) {
    if (lightProc.running) { pendingLight = args; return }
    lightProc.command = args
    lightProc.running = true
  }

  function refreshBurst() {
    burstLeft = 5
    burstTimer.restart()
  }

  Process {
    id: readerProc
    onExited: function(exitCode) { Qt.callLater(panel.refresh) }
  }

  Process {
    id: ecCmdProc
    onExited: function(exitCode) {
      refreshBurst()
      Qt.callLater(drainEcCommand)
    }
  }

  Process {
    id: displayProc
    onExited: function(exitCode) { refreshBurst() }
  }

  Process {
    id: screenOffProc
  }

  Process {
    id: killProc
    onExited: function(exitCode) {
      refreshBurst()
      if (killQueue.length > 0) runKill(killQueue.shift())
    }
  }

  Process {
    id: lightProc
    onExited: function(exitCode) {
      refreshBurst()
      // A click that arrived while this one was still going is queued, not
      // dropped: the last request runs the moment the helper exits.
      if (pendingLight !== null) {
        var args = pendingLight
        pendingLight = null
        lightProc.command = args
        lightProc.running = true
      }
    }
  }

  Timer {
    id: burstTimer
    interval: 260
    repeat: true
    onTriggered: {
      panel.refresh()
      if (--burstLeft <= 0) stop()
    }
  }
}
