// Page-local derived state for the Settings page. Reads the page's own probe
// output (`stats`), not the panel's shared store.
//
// The fan-reader card offers "install" only while no fan is readable and the
// controller reports a reader is needed, and "uninstall" only while the
// privileged reader is installed. Both readings come from the `fan` group.

function fanInstallVisible(stats) {
  return !!(stats && stats.fan === null && stats.ecFan)
}

function fanUninstallVisible(stats) {
  return !!(stats && stats.ecReader)
}
