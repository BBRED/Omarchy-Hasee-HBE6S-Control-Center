import QtQuick
import "../../components/common"

//! The CPU page's own collector. It leaves only the `cpu` group in the
//! sysstat stream: the integrated GPU has its own page now, so nothing on
//! this page samples the i915 counters.
PageProbe {
  groups: ["cpu"]
}
