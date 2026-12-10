import QtQuick
import "../../components/common"

//! The Control page's own collector. Only the `ec` group is left in the
//! sysstat stream: the GPU overclock card reads the bridge's clock offsets from
//! that slice. The display-mode cards stay panel-level (their optimistic
//! override lives on the panel), so they are not collected here.
PageProbe {
  groups: ["ec"]
}
