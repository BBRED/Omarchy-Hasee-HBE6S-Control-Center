import QtQuick
import "../../components/common"

// The process page's own collector around `service/sysstat`.
//
// It samples the "procs" group, the "ports" group and the iGPU client list
// from the root bridge, and only while the page it belongs to is the one
// showing and the panel is open: a hidden page and a closed panel never run
// this process. The parsed sample lands on `stats`, which the page exposes to
// its own bindings.
PageProbe {
  id: probe

  // The page this collector feeds and the panel it lives in. The page sets
  // both when it instantiates the probe.
  property Item page
  property var panel

  groups: ["procs", "ports", "igpu"]

  active: page !== null && page.visible && panel !== null && panel.opened === true
}
