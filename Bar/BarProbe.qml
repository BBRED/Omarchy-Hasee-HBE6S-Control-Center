import QtQuick
import "../components/common"
import "BarLogic.js" as BarLogic

//! The bar's own collector around `service/sysstat`.
//!
//! A thin wrapper over PageProbe that knows only the groups the bar's mark
//! draws — the same groups Panel.qml's barProbeGroups derives from the bar
//! switches. The panel keeps its own collector for the pages; this probe
//! keeps the bar's figures warm even while the panel is closed, and never
//! pays for groups the bar does not show.
//!
//! `settings` is the widget's inline settings object (the same keys the
//! panel's settings page writes). The probe's `stats`, `sampled`,
//! `readFailed`, `raw` and `statsChanged()` come straight from PageProbe.

PageProbe {
  id: barProbe

  // The widget's inline settings object: { barShowCpu: true, ... }.
  property var settings: ({})

  // Resolved bar switches, e.g. { barCpu: true, ... }. When the widget does
  // not pass its own, they come from this probe's settings object.
  property var switches: null

  // Only the groups the bar currently draws.
  groups: BarLogic.probeGroups(switches || BarLogic.switches(settings))

  // The bar readout lives outside any page: it is always active while the
  // widget is on the bar, so the figures stay warm whether the panel is
  // open or closed.
  active: true

  intervalSec: 3
}
