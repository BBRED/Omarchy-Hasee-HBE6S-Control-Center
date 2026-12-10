import QtQuick

// Formatting and grouping for the user-editable physical port map.
QtObject {
  function regionName(panel, strings, region) {
    var _lang = strings.language
    if (region === "left") return strings.t("ports.left")
    if (region === "right") return strings.t("ports.right")
    return strings.t("ports.rear")
  }

  function regionPorts(panel, strings, region) {
    var list = panel.portMap ? panel.portMap[region] : null
    return Array.isArray(list) ? list : []
  }

  function regionRows(panel, strings, region) {
    var list = panel.regionPorts(region)
    var kept = []
    var emptyNames = []
    for (var i = 0; i < list.length; i++) {
      var e = list[i]
      var devices = e.usb && e.usb !== "" ? panel.socketDevices(e.usb) : []
      if (devices.length > 0 || panel.portEntryConnected(e))
        kept.push({ entry: e, devices: devices })
      else if ((e.label || "") !== "USB")
        // A bare "USB" entry adds nothing to the summary; it appears as its
        // own row the moment something is plugged into it.
        emptyNames.push(e.label || e.usb || e.display || e.ethernet || "")
    }
    return { kept: kept, emptyNames: emptyNames }
  }

  function socketDevices(panel, strings, socket) {
    var out = []
    if (socket === "") return out
    for (var i = 0; i < panel.ports.length; i++) {
      var p = panel.ports[i]
      if (p.kind === "usb" && p.socket === socket) out.push(p)
    }
    return out
  }

  function portEntryConnected(panel, strings, entry) {
    if (!entry) return false
    if (entry.headset) {
      for (var i = 0; i < panel.ports.length; i++)
        if (panel.ports[i].kind === "headset") return panel.ports[i].state === "connected"
      return false
    }
    if (entry.usb && entry.usb !== "") return panel.socketDevices(entry.usb).length > 0
    if (entry.display && entry.display !== "") {
      for (var i = 0; i < panel.ports.length; i++)
        if (panel.ports[i].kind === "display" && panel.ports[i].name === entry.display)
          return panel.ports[i].state === "connected"
      return false
    }
    if (entry.ethernet && entry.ethernet !== "") {
      for (var i = 0; i < panel.ports.length; i++)
        if (panel.ports[i].kind === "ethernet" && panel.ports[i].name === entry.ethernet)
          return panel.ports[i].state === "connected"
      return false
    }
    return false
  }

  function entryDisplayText(panel, strings, entry) {
    if (!entry.display || entry.display === "") return ""
    for (var i = 0; i < panel.ports.length; i++) {
      var p = panel.ports[i]
      if (p.kind === "display" && p.name === entry.display) {
        if (p.state !== "connected") return ""
        return p.detail !== "" ? p.detail : strings.t("ports.plugged")
      }
    }
    return ""
  }

  function entryDisplayModel(panel, strings, entry) {
    if (!entry.display || entry.display === "") return ""
    for (var i = 0; i < panel.ports.length; i++) {
      var p = panel.ports[i]
      if (p.kind === "display" && p.name === entry.display && p.state === "connected")
        return p.model || ""
    }
    return ""
  }

  function speedText(panel, strings, mbps) {
    var _lang = strings.language
    var v = parseFloat(mbps)
    if (!isFinite(v) || v <= 0) return ""
    if (v >= 1000) return strings.t("ports.speedGbps").arg(panel.numbered(v / 1000, 1))
    return strings.t("ports.speedMbps").arg(panel.numbered(v, v < 10 ? 1 : 0))
  }

  function deviceText(panel, strings, device) {
    var speed = panel.speedText(device.speed)
    if (speed === "") return device.name
    return device.name + " \u00b7 " + speed
  }

  function fittedText(panel, strings, text, limit) {
    var t = String(text === null || text === undefined ? "" : text)
    return t.length > limit ? t.slice(0, Math.max(1, limit - 1)) + "\u2026" : t
  }

  function busText(panel, strings, part) {
    var bus = part.bus !== undefined ? part.bus : ""
    var raw = part.speed !== undefined && part.speed !== "" ? String(part.speed) : ""
    if (bus.indexOf("USB") === 0) return panel.speedText(raw)
    var bits = []
    if (bus !== "") bits.push(bus)
    if (raw !== "") {
      // A USB link is measured in Mbps, a PCI one in GT/s.
      if (bus.indexOf("PCIe") === 0) bits.push(raw + " GT/s")
      else bits.push(panel.speedText(raw))
    }
    return bits.join(" \u00b7 ")
  }

  function socketText(panel, strings, entry) {
    var _lang = strings.language
    var devices = entry.usb && entry.usb !== "" ? panel.socketDevices(entry.usb) : []
    if (devices.length === 0) return strings.t("ports.empty")
    var bits = []
    for (var i = 0; i < devices.length; i++) {
      var bus = panel.busText(devices[i])
      var name = panel.fittedText(devices[i].name, 28)
      bits.push(bus !== "" ? bus + " \u00b7 " + name : name)
    }
    return bits.join(", ")
  }

  function portEntryHasDevice(panel, strings, entry) {
    if (!entry) return false
    if (entry.usb && entry.usb !== "") return panel.socketDevices(entry.usb).length > 0
    return panel.portEntryConnected(entry)
  }

  function portEntryText(panel, strings, entry) {
    var _lang = strings.language
    if (!entry) return ""
    if (entry.usb && entry.usb !== "") {
      var devices = panel.socketDevices(entry.usb)
      if (devices.length === 0) return strings.t("ports.empty")
      var names = []
      for (var i = 0; i < devices.length; i++) names.push(devices[i].name)
      return names.join(", ")
    }
    if (entry.headset) {
      return panel.portEntryConnected(entry) ? strings.t("ports.plugged") : strings.t("ports.empty")
    }
    if (entry.display && entry.display !== "") {
      // A display connector names the mode it runs in, which is worth more
      // than a plain "connected".
      for (var i = 0; i < panel.ports.length; i++) {
        if (panel.ports[i].kind !== "display" || panel.ports[i].name !== entry.display) continue
        if (panel.ports[i].state !== "connected") return strings.t("ports.empty")
        return panel.ports[i].detail !== "" ? panel.ports[i].detail : strings.t("ports.plugged")
      }
      return strings.t("ports.empty")
    }
    if (entry.ethernet && entry.ethernet !== "") {
      return panel.portEntryConnected(entry) ? strings.t("ports.plugged") : strings.t("ports.empty")
    }
    // A socket with no source behind it: an empty one, or a charge-only
    // device, which the kernel never enumerates. The page says as much, so
    // the row states the visible fact.
    return strings.t("ports.empty")
  }
}
