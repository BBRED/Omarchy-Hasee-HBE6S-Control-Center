import QtQuick
import "../../components/common"

//! The Power page's own collector. Only the `battery` and `ec` groups are left
//! in the sysstat stream: the charge cards read the pack, and the power-source
//! row reads the bridge's adapter/battery state, so nothing else is sampled.
PageProbe {
  groups: ["battery", "ec"]
}
