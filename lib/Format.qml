import QtQuick
import qs.Commons as Commons
import "../Model.js" as Model

// Numeric formatting and meter helpers. No panel state is stored here.
QtObject {
  function decodePath(url) {
    var path = String(url || "")
    if (path.indexOf("file://") === 0) path = path.substring(7)
    try {
      path = decodeURIComponent(path)
    } catch (e) {
    }
    return path
  }

  function percent(value) {
    return value === null || value === undefined ? "" : Commons.I18n.formatNumber(value, 0) + "%"
  }

  function degree(value) {
    return value === null || value === undefined ? "" : Commons.I18n.formatNumber(value, 0) + "\u00B0"
  }

  function celsius(value) {
    return value === null || value === undefined ? "" : Commons.I18n.formatNumber(value, 0) + " \u00B0C"
  }

  function watts(value) {
    return value === null || value === undefined ? "" : Commons.I18n.formatNumber(value, 1) + " W"
  }

  function megabytes(value) {
    return value === null || value === undefined ? "" : Commons.I18n.formatNumber(value, 0) + " MB"
  }

  function numbered(value, decimals) {
    return Commons.I18n.formatNumber(value, decimals)
  }

  function fill(value, max) {
    return Model.fraction(value, max)
  }

  function heatColor(value, warm, hot, urgent, foreground) {
    return Model.level(value, warm, hot) >= 2 ? urgent : foreground
  }
}
