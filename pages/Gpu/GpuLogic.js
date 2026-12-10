// Page-local derived state for the GPU page. Reads the page's own probe
// output (`stats`), not the panel's shared store.
//
// `panel` is the panel root: formatting helpers stay panel-level, the data
// comes from the page's probe.

function vramText(stats, panel, strings) {
  var gpu = stats ? stats.gpu : null
  if (!gpu || gpu.vramUsed === null || gpu.vramTotal === null) return ""
  return strings.t("values.megabytesOf")
    .arg(panel.numbered(gpu.vramUsed, 0))
    .arg(panel.numbered(gpu.vramTotal, 0))
}
