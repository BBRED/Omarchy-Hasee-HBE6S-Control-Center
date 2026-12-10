# Hasee HBE6S 控制中心

## 结构

| Path | 用途 |
|------|---------|
| `Panel.qml` | 面板外壳：注册、页面切换、样式、动作、设置、IPC 与键盘处理。它本身不采集——外壳需要的 `ec`、`display` 由 `components/common/PanelProbe.qml` 提供 |
| `Bar/` | 自包含的顶栏读数小组件：`BarWidget.qml`、它自己的 `BarProbe.qml` 采集器和 `BarLogic.js` |
| `pages/<Name>/` | 面板每个页面一个自包含文件夹（概览、处理器、显卡、内存、磁盘、网络、进程、键盘、电源、控制、设置、接口）：`<Name>Page.qml`、页面自有的 `<Name>Probe.qml` 采集器、用于页面本地派生状态的 `<Name>Logic.js`，以及存放页面本地控件的 `components/` |
| `pages/qmldir` | 页面注册表：每个页面文件夹一行 |
| `components/` | 共享构件（Meter、CardBox、StatRow、ToggleRow、GroupBox、TileCard、LineChart），以及 `PanelContent.qml`、`FloatingPanel.qml`、`common/PageProbe.qml` 采集器外壳和 `common/PanelProbe.qml` 面板外壳采集器 |
| `lib/` | 职责单一的 QML 模块：`Format.qml`（格式化）、`Readout.qml`（读数文本）、`Ports.qml`（接口映射）、`Hardware.qml`（动作与工作进程） |
| `service/` | EC 与辅助脚本（`ec-bridge`、`sysstat`、`proc-kill`、`ec-command`、`ec-fan-rpm`、`display-mode`、`light-set`、`install-fan-reader`） |
| `Model.js` | 共享数据模型与格式化辅助函数 |
| `i18n/` | 翻译（zh-CN、en） |

### 各部分如何协作

数据采集与绘制它的部分放在一起：面板关闭时，`Bar/BarProbe.qml` 保持顶栏
数据的更新；每个 `pages/<Name>/<Name>Probe.qml` 只在自己的页面可见且面板
打开时采样；而 `Panel.qml` 本身不采样：面板外壳和覆盖设置的双向同步所需的
`ec`、`display` 由 `components/common/PanelProbe.qml` 单独采集。隐藏的页面永远不会为采样付出代价。参见
`pages/README.md` 中的页面文件夹契约以及如何添加或删除页面。

## 安装

```bash
omarchy plugin add https://github.com/BBRED/Omarchy-Hasee-HBE6S-Control-Center.git --enable
```

## 卸载

```bash
omarchy plugin remove Hasee-HBE6S-Control-Center
```

## 更新

```bash
omarchy plugin update Hasee-HBE6S-Control-Center
```

## 致谢

分组进程表（同名进程折叠为一行可展开的行，并支持对整组结束任务）的设计
借鉴自
[Murali-lns/omarchy-task-manager](https://github.com/Murali-lns/omarchy-task-manager)。


一个针对整机本身的 Omarchy shell 顶栏小组件：顶栏显示 CPU 与 GPU 的占用率和
温度，其余全貌——风扇转速、显存、功耗、负载均值、内存、磁盘 I/O、网络
吞吐、进程表、厂商控制中心和键盘灯效——则显示在它背后的面板里。

面板分为十二个标签页—— 概览 / 处理器 / 显卡 / 内存 / 磁盘 / 网络 /
进程 / 键盘 / 电源 / 控制 / 设置 / 接口（Overview / CPU / GPU / Memory / Disk / Network /
Processes / Keyboard / Power / Control / Settings / Ports in English）——每行六个，因此
一页即可适配笔记本屏幕，而不必一长到底。

```
CPU 12% 61°   GPU 45% 49°      ← the bar
```

```
Hasee HBE6S 控制中心                                     ← click the bar
───────────────────────────────────────────────────────────────
概览   处理器  显卡   内存   磁盘   网络
进程   键盘    电源   控制   设置
───────────────────────────────────────────────────────────────
概览
CPU                                      12%  61°          ▓▓▓░░░░░░
Graphics                                 45%  49°          ▓▓▓▓░░░░░
Memory                             41% · 12.8 / 31.2 GB     ▓▓▓▓░░░░░
Root                               41% · 188.4 / 476.9 GB  ▓▓▓▓░░░░░
Read / Write                        1.8 / 0.4 MB/s
Down / Up                           312.5 / 44.0 KB/s
Battery                             Discharging · 76%
───────────────────────────────────────────────────────────────
Fan
CPU fan                            1450 转/分 · auto
GPU fan                             980 转/分 · auto
```

| Tab | 页面 |
|---|---|
| 概览 / Overview | CPU、GPU、内存的条形图，以及每个物理硬盘一个区块（名称 · 容量、带已用量的使用条，加上各自的读写条）；每个网络来源一行，显示该接口自身的流量；电池状态；以及带风扇读取器按钮的风扇行 |
| 处理器 / CPU | 图表优先：每核柱状图（每个逻辑 CPU 一根柱，0–100 %，无标题）和负载均值折线图（最近 60 次轮询的 1 / 5 / 15 分钟数据）；其下是占用率、温度和频率的条形图（频率相对其最大值），然后是线程数、封装功耗、功耗墙与睿频状态 |
| 显卡 / GPU | 显卡名称、占用率、温度、显存与功耗 |
| 内存 / Memory | 内存使用量仪表，以及可用、缓存与交换分区 |
| 磁盘 / Disk | 根文件系统仪表、汇总读/写、每个物理硬盘一行（各自的读/写速率和容量），以及每个真实文件系统一行（挂载点、使用率、已用/总量） |
| 网络 / Network | 每个处于活动状态的接口一行（Wi-Fi、以太网、蓝牙共享、VPN），各自显示来自 `net.interfaces` 的下载/上传速率 |
| 进程 / Processes | 按瞬时 CPU 占用排名的前十二个进程（不含内核线程——它们没有 argv，也无法被发送信号），每行含名称、CPU %、以 MB 计的常驻内存、PID 以及一个运行 `proc-kill` 的 结束 / End 按钮 |
| 键盘 / Keyboard | 键盘灯效：分区（键盘、左侧、右侧）、八种灯效、三档亮度、六种颜色、一个灯效总开关、Win 键锁定与键盘灯常亮开关、控制器被占用时的提示，以及一个回读各分区的按钮 |
| 电源 / Power | 电量、状态、放电速率、健康度、循环次数 |
| 控制 / Control | 散热模式、风扇全速、关机充电（AOU）、GPU 超频、供电来源；显示模式与关闭屏幕 |
| 设置 / Settings | 刷新间隔（1 / 2 / 3 / 5 / 10 s）以及顶栏显示内容（占用率 + 温度 / 仅占用率 / 仅温度，CPU 与 GPU 可分别开关） |
| 接口 / Ports | 左/右/后三个区域的机身接口映射，已检测到的 USB / 显示 / 以太网 / 耳机设备，以及任何未映射的接口 |

## 使用方法

- 左键点击打开面板；点击标签页进行切换。选中键盘页（或其读取按钮）会向
  bridge 请求当前的灯效分区——那里的每一次读取都是向键盘控制器发送的一条
  报文，因此绝不会在后台轮询。
- 右键点击立即刷新。`r` 从键盘刷新，Escape 关闭，Tab 移动到同一顶栏分区内
  的下一个面板。
- 卡片宽度随页面而定（普通页 560 px，进程/端口页 680 px），高度以屏幕允许为限；当页面内容比它高时（较矮的
  笔记本屏幕），会滚动——鼠标滚轮、`j` / `k` 或方向键——并且还能滚动时
  角落里会出现一个小小的 ↕。
- `omarchy-shell Hasee-HBE6S-Control-Center toggle` 可通过键绑定打开它。
- 其他显示器上的顶栏会跟随刷新；只有面板刷新得更快（间隔的两倍），因为
  只有那时才有人在看它。

## 设置

全部都保存在 `~/.config/omarchy/shell.json` 中该小组件的条目里（或设置
应用的顶栏小组件页面）。设置页通过 shell API 写入它们，因此在那里点击后
立即生效：

| Key | 默认值 | 含义 |
|---|---|---|
| `refreshIntervalSec` | `3` | 轮询间隔，1–60 s；面板提供 1 / 2 / 3 / 5 / 10 s。 |
| `barShowCpu` | `true` | 在顶栏显示 CPU 用量组。 |
| `barShowCpuTemp` | `true` | 在顶栏显示 CPU 温度。 |
| `barShowGpu` | `true` | 在顶栏显示 GPU 用量组。 |
| `barShowGpuTemp` | `true` | 在顶栏显示 GPU 温度。 |
| `barShowFan` | `true` | 在顶栏显示风扇转速。 |
| `barShowMemory` | `true` | 在顶栏显示内存。 |
| `barShowNetwork` | `true` | 在顶栏显示网络吞吐。 |
| `portMap` | `{}` | 端口页的自定义端口名映射（一般不手改，页面里直接编辑）。 |

```bash
omarchy bar set Hasee-HBE6S-Control-Center refreshIntervalSec 5
omarchy bar set Hasee-HBE6S-Control-Center barShowGpu false
```

## 它读取什么

除 GPU 计数器外，所有数据都来自 `/proc` 和 `/sys`，因此一次读取代价很小。
一次轮询约耗时 200 ms，几乎全部花在那一次 `nvidia-smi --query-gpu` 调用
上，这也是间隔可配置、且顶栏轮询比面板更慢的原因。

| 指标 | 来源 |
|---|---|
| CPU 占用率 | `/proc/stat` 相对上一次轮询的差值，缓存在 `$XDG_RUNTIME_DIR/Hasee-HBE6S-Control-Center-$UID/cpu.stat` |
| CPU 温度 | `coretemp` / `k10temp` / `zenpower` / `cpu_thermal` 的 `temp1_input`，否则取最热的非存储 hwmon 芯片 |
| GPU | `nvidia-smi`（占用率、温度、风扇 %、功耗、显存）；AMD 通过 sysfs 的 `gpu_busy_percent`；其他显卡只有名称一节 |
| 风扇 | `/sys/class/hwmon` 中最快的 `fan*_input`，否则取 ThinkPad ACPI 风扇，否则取两个嵌入式控制器风扇（见下文） |
| 内存 | `/proc/meminfo` — 使用量、可用、缓存与交换分区 |
| 负载 | `/proc/loadavg` |
| 磁盘 | `/proc/diskstats` 中整块硬盘（`nvme*n*`、`sd*`、`vd*`、`mmcblk*`）在轮询间隔内的扇区计数器，每块硬盘一行；根文件系统与每个真实文件系统一行，用 `df -P` 和 `/proc/mounts` |
| 网络 | `/proc/net/dev` 中非虚拟接口在轮询间隔内累计的字节计数器；以最繁忙者作为所报接口 |
| 进程 | 对每个 pid 扫一遍 `/proc/<pid>/stat`、`statm` / `status`；CPU 是轮询间隔内的 jiffy 差值，表中显示最繁忙的十二个 |

机器无法报告的指标为 `null`，小组件会省略那一行，因此 `nvidia-smi` 对风扇
转速回答 `N/A` 时绝不会变成一个数字。每个区块、每个字段都可独立为空：

```json
"memory": { "usage": 41.2, "usedGb": 12.8, "totalGb": 31.2,
            "availableGb": 18.4, "cachedGb": 9.6,
            "swapTotalGb": 8.0, "swapUsedGb": 0.2, "swapUsage": 2.5 },
"disk": { "readMb": 1.8, "writeMb": 0.4, "usage": 41, "usedGb": 188.4, "totalGb": 476.9,
          "drives": [ { "name": "nvme0n1", "readMb": 1.8, "writeMb": 0.4, "sizeGb": 476.9 } ],
          "mounts": [ { "mount": "/", "device": "/dev/nvme0n1p2", "fstype": "ext4",
                        "usage": 41, "usedGb": 188.4, "totalGb": 476.9 } ] },
"net":   { "rxKb": 312.5, "txKb": 44.0, "iface": "wlan0" },
"procs": [ { "pid": 4242, "name": "firefox", "cpu": 12.4, "memMb": 812.0, "memPct": 2.6 } ]
```

磁盘与网络速率是相对上一次轮询的差值；计数器（以及进程表的 jiffy）保存在
小组件在 `$XDG_RUNTIME_DIR` 下的每用户运行时目录中，缓存冷启动或过期只会
多花一次 250 ms 的采样，而不会缺一行。`disk.usage` 是根文件系统，
`net.iface` 在没有物理接口承载流量时为空。读/写单位是 MB/s，网络速率面板
以 KB/s 打印，数值超过 1024 KB/s 后改用 MB/s。

采集是只读的：`sysstat` 只读取 `/proc`、`/sys` 并运行 `df`；它所做的任何
事都不会改变机器状态。

### 结束进程

进程页上的 结束 / End 按钮运行 `proc-kill`，而不是从 QML 直接发送信号。它
先发送 `SIGTERM`，仅当约三秒后进程仍在时才升级为 `SIGKILL`。它拒绝 PID 1、
内核线程（它们没有可读取的命令行）以及任何属于其他用户的进程，并以非零
值退出、给出面板可显示的消息，而不是留下一半的终止操作。

## EC bridge：风扇转速与厂商控制中心

一些笔记本——包括这台搭载 i9-13900HX 的 Hasee HBE6S——没有风扇 hwmon 节点，
也没有 ACPI 风扇接口。一切都藏在嵌入式控制器位于 I/O 端口 **0x6C（选择器）**
和 **0x68（命令/响应）** 的邮箱后面。这正是厂商的 Windows *Control Center*
（`ControlCenter_Installer_2_3_0_0.exe`，本地用 `innoextract` +
`ilspycmd` 反编译）通过其 `WTIOportDrv.sys` 端口驱动所驱动的同一接口，
下方的命令字节来自其 `ECManager.cs`：

| selector | command | 含义 |
|---|---|---|
| `0xDE` | `1` / `2` / `3` | 设置散热模式：办公 / 游戏 / 狂暴 |
| `0xDE` | `17` | 读取散热模式 |
| `0xDE` | `5` | 读取供电来源（3 = 电源适配器） |
| `0xDE` | `14` / `15` | 风扇全速 开 / 关 |
| `0xDE` | `16` | 读取风扇全速状态（1 开，2 关） |
| `0xDE` | `10` / `11` | 关机充电（AOU）开 / 关 |
| `0xDE` | `12` | 读取 AOU 状态（17 开，16 关） |
| `0xD5` | `24` / `25` | CPU 风扇转速计，低 / 高字节 |
| `0xD5` | `22` / `23` | GPU 风扇转速计，低 / 高字节 |
| `0xDD` | `32` / `35` | CPU / GPU 温度，°C |

这些端口需要 root，因此由一个小型服务独占它们，小组件本身从不请求特权：

```bash
sudo ~/.config/omarchy/plugins/Hasee-HBE6S-Control-Center/service/install-fan-reader
```

| Path | Mode | 用途 |
|---|---|---|
| `/usr/local/libexec/Hasee-HBE6S-Control-Center/ec-bridge` | root 0755 | 每 1.5 s 读取一次状态，并执行一张固定的十六个动作名称表——EC 邮箱上的九个硬件动作加上七条键盘灯效命令——以及经过校验的灯效请求 |
| `/etc/systemd/system/Hasee-HBE6S-Control-Center-fan.service` | root 0644 | 运行它，死亡时自动重启 |
| `/run/Hasee-HBE6S-Control-Center/state` | 0644 | 小组件读取的 JSON（风扇、模式、供电、开关、GPU 偏移、灯效分区、`blocked` / `disabled`） |
| /run/user/\*/Hasee-HBE6S-Control-Center/cmd | user 0700 | 收件箱：多数动作就是一个**文件名**（`mode-2`、`fanfull-on` 等）；灯效值以 `light.json` 到达 |

设计说明：

- **没有 sudoers 规则，点击时也不需要密码。** 动作以文件名的形式从一个
  用户所有的收件箱进入一张固定查找表——不解析任何内容，不涉及任何 shell，
  因此 root 守护进程只会执行这十六个动作。灯效是唯一携带内容的请求：
  `light.json` 在任何值到达控制器之前逐字段、逐范围校验，超出范围的请求
  会被丢弃。
- 守护进程会像厂商应用那样通过读回来验证一次模式更改，并在 EC 短暂忙碌时
  继续发布上一个有效状态。
- `EC 0x0A` 的第 5 位是风扇全速锁存位（`0x20` = 最大散热）；面板在每个风扇
  旁边显示为 `· 强冷` / `· auto`。
- 风扇**角色**来自命令接口，因此行显示为 `CPU fan` 和 `GPU fan`，而不是
  `Fan 1` / `Fan 2`。

### 功能对照

| 厂商功能 | 这里 |
|---|---|
| 散热模式：办公 / 游戏 / 狂暴 | ✅ 面板按钮，EC 读回，狂暴需接电源适配器 |
| 风扇全速 | ✅ 开关（实测 2990 → 7300 rpm） |
| 关机充电（AOU） | ✅ 开关——关机时为右侧 USB 口供电；开机充电不受影响 |
| GPU 超频（OC 模式） | ✅ 通过 NVML +100 MHz 核心 / +400 MHz 显存，与 `NvSetOC` 相同的值，并读回 |
| CPU / GPU 风扇转速、CPU / GPU 温度、供电来源 | ✅ 面板 |
| CPU 封装功耗、核心频率、PL1/PL2、睿频状态 | ✅ 面板——见下文"处理器细节" |
| 电池状态 | ✅ 电量、状态、放电速率、健康度（满充 ÷ 设计容量）、循环次数 |
| 显示模式 标准 / 护眼 / 夜间 | ✅ 通过 Omarchy 的夜灯调节色温（6500 / 5000 / 3500 K） |
| 一键关闭屏幕 | ✅ `hyprctl dispatch dpms off` |
| 键盘 / 侧面 RGB（UI）、Logo RGB（仅底层） | ✅ 键盘页提供键盘 / 左 / 右，带一个总开关、八种灯效、三档亮度和六种颜色；底层 `light-set` 仍可通过 `01 C0` / `03 C0` 以分区 3 控制 Logo |
| Win 键锁定、键盘灯常亮 | ✅ 键盘页开关——各一条 `07 C0` / `08 C0` 报文，因无读取命令而被记住 |

### 键盘灯效：硬性护栏之下的还原

厂商的灯效协议位于键盘控制器的厂商 HID collection（`mcucontrol.dll` 导入
`HID.DLL`，而非端口驱动），不在 EC 邮箱上。bridge 从 sysfs 发现它（VID
`1A2C`、PID `1512`、厂商 usage page `0xFF00`、report ID 为 0 的 64 字节输出
报文），因此发现过程不做任何设备 I/O，第一条报文就是第一次写入。

代码里只存在五种报文，此外什么都无法发送：

| Report | 含义 |
|---|---|
| `01 C0` | 分区电源掩码，`CloseLight` / `OpenLight` 使用 |
| `03 C0` | 设置一个分区的灯效、亮度、速度、方向和颜色 |
| `03 E0` | 读回一个分区（面板渲染的回复） |
| `07 C0` | Win 键锁定 开 / 关——一条报文，被记住，无读取命令 |
| `08 C0` | 键盘灯常亮超时（厂商值 `0` = 常亮，`30` = 默认）——一条报文，被记住 |

围绕它们的护栏：

- **键盘页的配置可在重启后存活。** 键盘控制器在断电时会忘掉一切，而
  `/run` 在开机时会被清空，因此每一次成功的灯效设置、总开关、键盘灯常亮
  与 Win 键锁定更改，还会写入
  `/var/lib/Hasee-HBE6S-Control-Center/lighting.json`。bridge 启动时会把该
  文件回放一遍：关闭的分区保持关闭，其余以各自上次的灯效、亮度、速度和
  颜色恢复。每分区的灯效槽位（`light-effects.json`）也移到了同一目录，并
  从 `/run` 下的旧位置做了一次性迁移。
- 一次只发一条报文，间隔至少 **0.4 s**，并且从不重试。
- 只在需要时读取分区——选中键盘页或按下读取按钮时。设置之后，bridge 乐观
  地更新自身状态并跳过读回，因为 close/open、RGB 设置加上一次四分区读回
  会是五条限速的 HID 报文（约 2 s），会让下一次点击等上 3–5 s。要获取权威
  状态请使用读取按钮。
- 第一次 `OSError`、设备缺失或回复缺失都会**在进程整个生命周期内锁存该
  接口**。bridge 永久停止写入，并在 `lighting.disabled`（bool）旁边发布
  `lighting.blocked`（一条简短原因字符串，健康时为 `null`）。面板以红色
  显示该原因，而不是假装点击生效了；重启 bridge 服务会清除锁存并再试一次。
- `/run/Hasee-HBE6S-Control-Center/lighting-off` 是一个硬性总闸：只要该标记
  文件存在，bridge 就拒绝所有灯效请求，并发布 `"disabled": true`。用
  `sudo touch /run/Hasee-HBE6S-Control-Center/lighting-off` 设置，用
  `sudo rm` 移除；灯效之外的一切照常工作。

四分区键盘参数报文被有意**弃用**。连发两次 `0B C0` 会把控制器的
interrupt-out 端点卡死到（先是 `ETIMEDOUT`，随后设备带着 `error -71` 从
USB 总线上掉落）只有冷关机再开机才能恢复的程度。它不会被发送，也没有
四分区 UI。

因此最坏情况如今是有界的：一条限速的、单一的、白名单内的报文；若失败，
bridge 会锁存并在面板中说明，而不是反复冲击控制器。报文布局仍留在反编译
源码（`ECManager.cs` 与 `mcucontrol.dll` 反汇编）中作为只读资料。

### 三种散热模式到底做了什么

在本机上实测（12 线程 CPU 负载，每模式 35 s，读数来自 EC bridge）：

| Mode | EC 值 | 负载下 CPU 温度 | CPU / GPU 风扇 | 特点 |
|---|---|---|---|---|
| 办公 / Office | `1` | 78 → 84 °C | ~2580 rpm | 安静；曲线几乎不升速，因此持续负载下运行较热并最终触发温控降频 |
| 游戏 / Gaming | `2` | 86 °C | ~4610 rpm | 均衡；风扇明显升速，温度趋于稳定 |
| 狂暴 / Turbo | `3` | 85 °C | ~5700 rpm | 最响、风量最大；厂商拒绝在电池供电下使用（需接适配器） |

它**不是**功耗墙的差异：三种模式下 RAPL 都读得 `PL1 = 105 W / PL2 = 157 W`，
NVIDIA 限制都读得 90 W。改变的是

- EC 的风扇曲线：EC `0x08` / `0x0B` 保存模式号，而 `0xCA` 随模式在
  `0x5B → 0x5E → 0x60` 之间移动（曲线/占空比上限），以及
- EC 内部自行强制执行的部分，操作系统无法将其视为 RAPL 限制看到。

实用提示：任何持续负载都不该用办公模式（因风扇被压制，比游戏模式更热）；
狂暴模式只在接适配器时才有意义。真正的自定义风扇曲线并不可行：固件没有
暴露占空比控制，唯一有文档的旋钮就是模式（而模式本身就*是*曲线选择）。

### 处理器细节：功耗、频率、限制、睿频

处理器区块还会随其余数据一起刷新，显示：

| Row | 来源 |
|---|---|
| 封装功耗 / Package power | 轮询间隔内对 RAPL `energy_uj` 的积分。该文件仅 root 可读，因此由 **bridge** 读取并发布瓦数；小组件本身仍然无需特权。 |
| 频率 / Frequency | `cpu*/cpufreq/scaling_cur_freq` 的均值，加上最高的 `cpuinfo_max_freq` |
| 功耗墙 / Power limits | RAPL `constraint_0`（PL1）与 `constraint_1`（PL2），单位瓦 |
| 睿频 / Turbo | `intel_pstate/no_turbo` 与 `max_perf_pct` |

启动后的第一次轮询没有封装功耗读数（它需要能量计数器的两个样本），回绕的
计数器按未测量处理，而不是当成一个巨大的数字。

### 有意未移植

| 厂商功能 | 原因 |
|---|---|
| MUX 开关（独显直连 / 集显模式） | `SysInfo.dll` 通过厂商驱动写入 BIOS NVRAM。在固件支持时，Omarchy 已经通过 `supergfxctl` 切换 MUX。 |
| SAGV、LCD 24/18-bit、S0ix | BIOS NVRAM 设置，理由同上——写入未知的 UEFI 变量正是让笔记本无法启动的方法。 |
| 四分区逐键灯效（`SetKbdFourAreas`） | 承载它的 `0B C0` 报文已被弃用（见上文），因此既不发送也不提供 UI；每分区编辑器以小得多的暴露面覆盖了同样的需求 |

在 bridge 安装之前，面板会说明转速计位于 EC 中并提供安装器，而不是声称
这台机器没有风扇传感器。概览页上的风扇行带有安装/移除按钮，同样的动作
也可以通过 IPC 使用：

```bash
omarchy-shell Hasee-HBE6S-Control-Center installReader       # install the bridge
omarchy-shell Hasee-HBE6S-Control-Center uninstallReader     # remove it
omarchy-shell Hasee-HBE6S-Control-Center setMode 2           # 1 office, 2 gaming, 3 turbo
omarchy-shell Hasee-HBE6S-Control-Center fanFull true
omarchy-shell Hasee-HBE6S-Control-Center aou true           # right-hand USB port while off
omarchy-shell Hasee-HBE6S-Control-Center oc true            # GPU clock offsets
omarchy-shell Hasee-HBE6S-Control-Center displayMode night  # standard | eye | night
omarchy-shell Hasee-HBE6S-Control-Center screenOff
```

同样的动作以文件名的形式进入 bridge 的收件箱，而不经过小组件
（`ec-command <name>`，下表每个名称都在 bridge 的表里）：

```bash
./ec-command mode-2           # mode-1 office | mode-2 gaming | mode-3 turbo
./ec-command fanfull-on       # fanfull-on | fanfull-off
./ec-command aou-on           # aou-on | aou-off
./ec-command oc-on            # oc-on | oc-off (NVML clock offsets)
./ec-command winlock-on       # winlock-on | winlock-off
./ec-command kbdled-on        # kbdled-on | kbdled-off
./ec-command light-on         # all four zones, brightness only
./ec-command light-off
./ec-command light-refresh    # read the four zones back

# per zone: light-set <zone|all> <effect 0-7> <brightness 0-255> <r> <g> <b> [speed 0-15]
./light-set 0 6 128 255 0 0 3  # keyboard, rainbow, mid, red (speed defaults to 3)
./light-set off 0              # keyboard lighting off
./light-set all 0 191 255 255 255   # every zone, steady, white
```

分区为 `0` 键盘、`1` 左侧、`2` 右侧、`3` Logo（仅底层；不在 UI 中显示）。
灯效为 `0` 常亮, `1` 钟摆, `2` 清风, `3` 海浪, `4` 呼吸, `5` 跃动, `6` 彩虹, `7` 流光.
`light-set` 只对请求做形状检查并向 shell 给出用法提示；
bridge 在发送报文之前会重新校验每个字段和范围。

## 测试

```bash
./sysstat --self-test        # injected GPU records, EC fixtures, bridge state, ec-command, disk / network / process samples, markup
node test/model.js           # payload validation, nullability, roles, control-center, lighting, disk / memory / process rows, markup
python3 ec-bridge --self-test    # port and HID protocols, the whitelist, report pacing, retired reports, light-request validation, published JSON
test/proc-kill.sh            # SIGTERM → SIGKILL, the PID 1 / kernel-thread / other-user refusals, and --check
```

bridge 的自测用一个假件替换端口层，因此协议覆盖无需 root、也不会触碰真实
的 EC。`test/proc-kill.sh` 只针对它自己启动的进程运行并清理它们，因此同样
不需要 root。

## 备注

- GPU 型号名称来自机器，因此在任何 `Text` 或 tooltip 看到它之前都会经过
  `Model.plain()`，面板中的每个文本出口都是 `Text.PlainText`。
- 小组件本身无需特权：它写的文件只是 `$XDG_RUNTIME_DIR` 下的 CPU、磁盘、
  网络和进程表计数器缓存，以及你自己收件箱中的文件名。硬件更改只通过
  root bridge 的固定表（EC 邮箱、NVML 偏移）、键盘控制器的四条许可报文，
  或 Omarchy 自己的夜灯发生。
