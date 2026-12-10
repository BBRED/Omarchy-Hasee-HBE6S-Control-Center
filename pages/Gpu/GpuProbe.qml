import QtQuick
import "../../components/common"

//! The GPU page's own collector. It leaves only the `gpu` group in the
//! sysstat stream: everything this page draws comes from that slice, so
//! nothing else is sampled while the page is on screen.
PageProbe {
  groups: ["gpu"]
}
