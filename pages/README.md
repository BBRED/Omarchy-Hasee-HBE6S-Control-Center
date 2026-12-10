# Page folders

Every page owns its own collection. A page folder is:

```text
pages/<Name>/
  <Name>Page.qml       # the visible page
  <Name>Probe.qml      # the page-owned collector
  <Name>Logic.js       # page-local derived state / helpers
  components/          # page-local widgets only
```

## Contract

- The page root exposes `property var panel` and `property var keyCatcher`.
- The page root exposes `property var stats`, fed by its own `<Name>Probe.qml`.
- Page-specific data reads come from `pageRoot.stats.<slice>`, not `pageRoot.pp.<slice>`.
- `pageRoot.pp` stays only for panel-level actions/settings/style (setTab, saveSetting, sendEcCommand, foreground, fontFamily, ...).
- The probe is `active: pageRoot.visible && panel.opened`, so a hidden page never samples.
- Cross-page UI widgets stay in `components/common/`; page-local widgets go in the page folder.
- Do not import another page's folder. Pages do not talk to each other.

## Registration

`pages/qmldir` keeps one line per page, so the folder import in `PanelContent.qml` keeps resolving the page type:

```qml
CpuPage Cpu/CpuPage.qml
```

and `PanelContent.qml` keeps one small block per page that mounts it on the shared card:

```qml
CpuPage {
  width: parent.width
  visible: owner.tab === 1
  panel: owner
  keyCatcher: keyCatcher
}
```

Adding a page = new folder + one `qmldir` line + one mount block. Removing a page = delete the folder and the two lines.
