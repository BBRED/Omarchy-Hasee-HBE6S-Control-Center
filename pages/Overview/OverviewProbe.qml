import QtQuick
import "../../components/common"

//! The overview page's own collector. It leaves only the groups the page
//! actually draws in the sysstat stream: the processor, the GPU, the fans,
//! memory, the drives, the network interfaces and the battery (the whole
//! machine's draw). Everything else is skipped, so the overview never pays
//! for a slice of the machine it does not show.
//!
//! `active` is bound on the instance in OverviewPage.qml: the page's own
//! visibility and the panel's open state, so a hidden page or a closed panel
//! never samples at all.
PageProbe {
  groups: ["cpu", "gpu", "fan", "memory", "disk", "net", "battery"]
}
