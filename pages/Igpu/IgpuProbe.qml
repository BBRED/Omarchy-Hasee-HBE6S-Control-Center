//! The integrated GPU page's collector. The i915 counters are root-only, so
//! the bridge publishes them in the `igpu` slice; this page samples only that
//! slice and only while it is showing and the panel is open.
import QtQuick
import "../../components/common"

PageProbe {
  groups: ["igpu"]
}
