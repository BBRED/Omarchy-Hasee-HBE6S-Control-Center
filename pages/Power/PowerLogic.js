// Page-local derived state for the Power page. Reads the page's own probe
// output (`stats`), not the panel's shared store.
//
// `strings` is the panel's i18n table, so the state labels keep exactly the
// same keys the rest of the panel uses.

function hasBattery(stats) {
  return !!(stats && stats.battery)
}

function batteryStateText(strings, state) {
  if (state === "fully-charged") return strings.t("battery.stateFull")
  if (state === "charging") return strings.t("battery.stateCharging")
  if (state === "discharging") return strings.t("battery.stateDischarging")
  if (state === "not-charging") return strings.t("battery.stateNotCharging")
  if (state === "empty") return strings.t("battery.stateEmpty")
  return strings.t("battery.stateUnknown")
}
