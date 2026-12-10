import QtQuick
import "."

//! The panel chrome's own collector.
//!
//! The panel is not a page: it owns registration, page switching and the
//! chrome around them. The only figures its chrome needs are the EC state
//! (fan-full support, the read-failed banner) and the display state (the
//! automatic eye/night mode and its override). Pages and the bar each own
//! their collectors, so nothing else is sampled here.
PageProbe {
  groups: ["ec", "display"]
  active: true
  intervalSec: 3
}
