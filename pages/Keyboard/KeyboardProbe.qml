import QtQuick
import "../../components/common"

//! The keyboard page's own collector. Only the `ec` group is left in the
//! sysstat stream: the lighting controller state, the zone table and the two
//! switches all come from that slice, so nothing else is sampled while the
//! page is on screen.
PageProbe {
  groups: ["ec"]
}
