// Page-local derived state for the memory page. Reads the page's own probe
// output (`stats`), not the panel's shared store.
//
// `panel` is the panel root: formatting helpers stay panel-level, the data
// comes from the page's probe.

function memoryText(stats, panel, strings) {
  var memory = stats ? stats.memory : null
  if (!memory || memory.usedGb === null || memory.totalGb === null) return ""
  return strings.t("values.gigabytesOf")
    .arg(panel.numbered(memory.usedGb, 1))
    .arg(panel.numbered(memory.totalGb, 1))
}
