import QtQuick
import "../../components/common"

//! The Disk page's own collector. It leaves only the `disk` group in the
//! sysstat stream: everything this page draws comes from that slice, so
//! nothing else is sampled while the page is on screen.
//!
//! `active` is bound on the instance in DiskPage.qml: the page's own
//! visibility and the panel's open state, so a hidden page or a closed panel
//! never samples at all.
PageProbe {
  groups: ["disk"]
}
