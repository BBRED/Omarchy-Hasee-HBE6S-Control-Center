{
  "schemaVersion": 1,
  "id": "zsh.system-monitor",
  "name": "System Monitor",
  "version": "2.4.0",
  "author": "zsh",
  "license": "MIT",
  "description": "CPU/GPU/fan/battery in the bar and panel, plus the vendor control center: thermal modes, fan full speed, GPU overclock, RGB lighting, display modes and switches.",
  "kinds": [
    "bar-widget"
  ],
  "entryPoints": {
    "barWidget": "Panel.qml"
  },
  "barWidget": {
    "displayName": "System Monitor",
    "description": "CPU and GPU usage and temperature at a glance. Click for fan speed, video memory, power draw, load, and memory.",
    "category": "System",
    "aliases": [
      "system",
      "sysstat",
      "gpu",
      "cpu"
    ],
    "allowMultiple": false,
    "defaultSection": "right",
    "defaults": {
      "refreshIntervalSec": 3,
      "barFigures": "both"
    },
    "schema": [
      {
        "key": "refreshIntervalSec",
        "type": "integer",
        "label": "Refresh interval (seconds)",
        "min": 1,
        "max": 60,
        "step": 1,
        "defaultValue": 3,
        "description": "Each refresh asks the GPU driver for its counters, which is the only expensive part of a reading. The open panel refreshes twice as often."
      },
      {
        "key": "barFigures",
        "type": "enum",
        "label": "Bar shows",
        "defaultValue": "both",
        "options": [
          {
            "value": "both",
            "label": "Usage and temperature"
          },
          {
            "value": "usage",
            "label": "Usage only"
          },
          {
            "value": "temperature",
            "label": "Temperature only"
          }
        ],
        "description": "What the bar readout carries. The panel always shows everything the machine reports."
      }
    ]
  }
}
