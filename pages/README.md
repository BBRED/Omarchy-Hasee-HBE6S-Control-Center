# 页面文件夹

每个页面拥有自己的采集逻辑。一个页面文件夹是：

```text
pages/<Name>/
  <Name>Page.qml       # 页面本体
  <Name>Probe.qml      # 页面自己的采集器
  <Name>Logic.js       # 页面本地的派生状态 / 工具函数
  components/          # 只放这个页面自己用的控件
```

## 契约

- 页面根元素暴露 `property var panel` 和 `property var keyCatcher`。
- 页面根元素暴露 `property var stats`，由它自己的 `<Name>Probe.qml` 供数。
- 页面特定的数据读取来自 `pageRoot.stats.<slice>`，而非 `pageRoot.pp.<slice>`。
- `pageRoot.pp` 仅保留给面板级动作/设置/样式（setTab、saveSetting、sendEcCommand、foreground、fontFamily 等）。
- 采集器的 `active: pageRoot.visible && panel.opened`，因此隐藏的页面绝不会采样。
- 跨页面的 UI 控件放在 `components/common/`；页面本地控件放在页面文件夹里。
- 不要导入其他页面的文件夹。页面之间互不通信。

## 注册

`pages/qmldir` 为每个页面保留一行，这样 `PanelContent.qml` 中的文件夹导入
才能继续解析页面类型：

```qml
CpuPage Cpu/CpuPage.qml
```

而 `PanelContent.qml` 为每个页面保留一个小块，把它挂载到共享卡片上：

```qml
CpuPage {
  width: parent.width
  visible: owner.tab === 1
  panel: owner
  keyCatcher: keyCatcher
}
```

添加一个页面 = 新文件夹 + 一行 `qmldir` + 一个挂载块。删除一个页面 = 删掉
文件夹和那两行。
