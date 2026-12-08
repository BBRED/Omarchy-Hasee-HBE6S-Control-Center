// Safe stand-in for the Panel root while the host's `panel: root` binding has not
// landed yet. Every page/component binding that drills into `panel.*` is
// evaluated once during creation; against this stub the evaluation is harmless
// (no TypeError) and the binding re-evaluates with real data as soon as the
// real panel is assigned. Values are chosen so that existing guards
// (`panel.cpu && ...`, `panel.x !== null`) take their "no data" branch.
function stub() {
  var fn = function() { return null }
  var s = {
    tab: -1,
    foreground: "transparent",
    urgent: "transparent",
    fontFamily: "monospace",
    readColour: "transparent",
    writeColour: "transparent",
    cpu: null,
    gpu: null,
    memory: null,
    disk: null,
    net: null,
    fan: null,
    fan2: null,
    ec: null,
    lightCurrent: null,
    lighting: null,
    ecReader: null,
    ecFan: null,
    fanMaxRpm: 0,
    kbdledState: 0,
    winlockState: 0,
    lightZone: "",
    displayMode: 0,
    pollSeconds: 5,
    barCpu: false,
    barGpu: false,
    barCpuTemp: false,
    barGpuTemp: false,
    barFan: false,
    barMemory: false,
    barNetwork: false,
    perCore: [],
    loadHistory: [],
    procs: [],
    driveIoHistory: {},
    netRateHistory: {},
    lightZones: [],
    portRegions: [],
    unmappedSockets: []
  }
  var methods = [
    "percent", "celsius", "degree", "rateKb", "rateMbAuto", "mountForDrive",
    "regionPorts", "regionRows", "regionName", "portEntryText",
    "entryDisplayText", "entryDisplayModel", "busText", "socketDevices",
    "effectLabel", "setLight", "toggleLight", "sendEcCommand", "setDisplayMode",
    "screenOff", "saveSetting", "manageFanReader"
  ]
  for (var i = 0; i < methods.length; i++) s[methods[i]] = fn
  return s
}
