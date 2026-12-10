import QtQuick
import "../../components/common"

//! The Settings page's own collector. Only the `fan` group is left in the
//! sysstat stream: the page draws only the fan-reader state (whether a fan is
//! readable at all, and whether the privileged reader is installed), which the
//! `fan` group carries as `fan`, `ecFan` and `ecReader`.
PageProbe {
  groups: ["fan"]
}
