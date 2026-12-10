import QtQuick
import "../../components/common"

//! The memory page's own collector. Only the `memory` group is left in the
//! sysstat stream: everything this page draws comes from that slice.
PageProbe {
  groups: ["memory"]
}
