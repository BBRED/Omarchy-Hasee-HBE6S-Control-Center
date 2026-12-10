// Page-local derived state for the Control page. Reads the page's own probe
// output (`stats`), not the panel's shared store.
//
// The GPU overclock card only appears when the EC bridge reports a clock
// offset at all, and its switch reflects whether a non-zero core offset is set.

function gpuOverclockVisible(stats) {
  return !!(stats && stats.ec && stats.ec.oc !== null)
}

function gpuOverclockOn(stats) {
  return !!(stats && stats.ec && stats.ec.oc !== null && stats.ec.oc.core > 0)
}
