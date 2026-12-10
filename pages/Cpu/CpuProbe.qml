import QtQuick
import "../../components/common"

//! The CPU page's own collector. It leaves only the `cpu` group in the
//! sysstat stream: everything this page draws comes from that slice, so
//! nothing else is sampled while the page is on screen.
PageProbe {
  groups: ["cpu"]
}
