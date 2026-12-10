# Hasee HBE6S Control Center

## Structure

| Path | Purpose |
|------|---------|
| `Panel.qml` | The panel shell: root state, actions, settings, IPC and keyboard handling. It only samples the two slices its own chrome needs (`ec`, `display`) — the bar and every page own their own collectors |
| `Bar/` | The top-bar readout as a self-contained widget: `BarWidget.qml`, its own `BarProbe.qml` collector and `BarLogic.js` |
| `pages/<Name>/` | One self-contained folder per panel page (Overview, Cpu, Gpu, Memory, Disk, Network, Process, Keyboard, Power, Control, Settings, Ports): `<Name>Page.qml`, a page-owned `<Name>Probe.qml` collector, `<Name>Logic.js` for page-local derived state, and `components/` for page-local widgets |
| `pages/qmldir` | The page registry: one line per page folder |
| `components/` | Shared building blocks (Meter, CardBox, StatRow, ToggleRow, GroupBox, TileCard, LineChart), plus `PanelContent.qml`, `FloatingPanel.qml` and the `common/PageProbe.qml` collector shell |
| `lib/` | Focused QML modules: `Format.qml` (formatting), `Readout.qml` (readout text), `Ports.qml` (port map), `Hardware.qml` (actions and worker processes) |
| `service/` | EC and helper scripts (`ec-bridge`, `sysstat`, `proc-kill`, `ec-command`, `ec-fan-rpm`, `display-mode`, `light-set`, `install-fan-reader`) |
| `Model.js` | Shared data model and formatting helpers |
| `i18n/` | Translations (zh-CN, en) |

### How the pieces fit

Data collection lives with what draws it: `Bar/BarProbe.qml` keeps the top-bar
figures warm while the panel is closed, each `pages/<Name>/<Name>Probe.qml`
samples only while its own page is visible and the panel is open, and
`Panel.qml` itself only samples `ec` and `display` for the panel chrome and
the override round-trips. A hidden page never pays for a sample. See
`pages/README.md` for the page-folder contract and how to add or remove a page.

## Install

```bash
omarchy plugin add https://github.com/BBRED/Omarchy-Hasee-HBE6S-Control-Center.git --enable
```

## Remove

```bash
omarchy plugin remove Hasee-HBE6S-Control-Center
```

## Update

```bash
omarchy plugin update Hasee-HBE6S-Control-Center
```

## Credits

The grouped process table (same-name processes collapsed into one expandable
row, with group end-task) is modelled after
[Murali-lns/omarchy-task-manager](https://github.com/Murali-lns/omarchy-task-manager).


An Omarchy shell bar widget for the machine itself: CPU and GPU usage and
temperature in the bar, and the rest of the picture — fan speed, video memory,
power draw, load average, memory, disk I/O, network throughput, the process
table, the vendor control center and keyboard lighting — in the panel behind it.

The panel is paged into twelve tabs — 概览 / 处理器 / 显卡 / 内存 / 磁盘 / 网络 /
进程 / 键盘 / 电源 / 控制 / 设置 / 接口 (Overview / CPU / GPU / Memory / Disk / Network /
Processes / Keyboard / Power / Control / Settings / Ports in English) — six per row, so
one page fits a laptop screen instead of one long scroll.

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

| Tab | Page |
|---|---|
| 概览 / Overview | bars for CPU, GPU, memory, and one block per physical drive (name · size, usage bar with the used amount, plus its own read and write bars); one row per network source with that interface's own traffic; battery state; and the fan rows with the fan-reader button |
| 处理器 / CPU | charts first: a per-core bar chart (one bar per logical CPU, 0–100 %, no caption) and a load-average line chart (1 / 5 / 15 min over the last 60 polls); below them bars for usage, temperature and frequency (clock against its maximum), then threads, package power, power limits and turbo state |
| 显卡 / GPU | the card's name, usage, temperature, VRAM and power draw |
| 内存 / Memory | memory usage meter, plus available, cached and swap |
| 磁盘 / Disk | root filesystem meter, aggregate read / write, one row per physical drive (its own read / write rate and size), and one row per real filesystem (mount point, usage, used / total) |
| 网络 / Network | one row per interface that is up (Wi-Fi, ethernet, Bluetooth tethering, VPN), each with its own download / upload rate from `net.interfaces` |
| 进程 / Processes | the top twelve processes by instantaneous CPU (kernel threads excluded — they have no argv and cannot be signalled), each row with name, CPU %, resident memory in MB, PID and an 结束 / End button that runs `proc-kill` |
| 键盘 / Keyboard | keyboard lighting: zone (keyboard, left side, right side), eight effects, three brightness steps, six colours, one light on/off toggle, the Win-key-lock and keyboard-light-always-on switches, a blocked-controller notice, and a button to read the zones back |
| 电源 / Power | battery charge, state, discharge rate, health, cycles |
| 控制 / Control | thermal modes, fan full speed, charge-while-off (AOU), GPU overclock, power source; display modes and screen off |
| 设置 / Settings | refresh interval (1 / 2 / 3 / 5 / 10 s) and what the bar shows (usage + temperature / usage only / temperature only, with separate CPU and GPU toggles) |
| 接口 / Ports | the chassis port map for left / right / rear regions, detected USB / display / ethernet / headset devices, and any unmapped sockets |

## Using it

- Left click opens the panel; click a tab to page it. Selecting the keyboard
  tab (or its read button) asks the bridge for the current lighting zones —
  every read there is a report to the keyboard controller, so it is never
  polled in the background.
- Right click refreshes now. `r` refreshes from the keyboard, Escape closes, Tab
  moves to the next panel in the same bar section.
- The card is 430 px wide and as tall as the screen allows; when the content of
  a page is taller than that (short laptop panels), it scrolls — mouse wheel,
  `j` / `k`, or the arrow keys — and a small ↕ appears in the corner while it
  can.
- `omarchy-shell Hasee-HBE6S-Control-Center toggle` opens it from a keybinding.
- Bars on other monitors follow a refresh; only the panel refreshes faster
  (twice the interval) because that is the only time someone is reading it.

## Settings

All four live in the widget's entry in `~/.config/omarchy/shell.json` (or the
Settings app's bar widget page). The Settings page writes them through the
shell API, so a click there takes effect at once:

| Key | Default | Meaning |
|---|---|---|
| `refreshIntervalSec` | `3` | Poll interval, 1–60 s; the panel offers 1 / 2 / 3 / 5 / 10 s. |
| `barFigures` | `both` | `both`, `usage`, or `temperature`. The panel always shows everything. |
| `barShowCpu` | `true` | Show the CPU group in the bar. |
| `barShowGpu` | `true` | Show the GPU group in the bar. |

```bash
omarchy bar set Hasee-HBE6S-Control-Center refreshIntervalSec 5
omarchy bar set Hasee-HBE6S-Control-Center barFigures temperature
omarchy bar set Hasee-HBE6S-Control-Center barShowGpu false
```

## What it reads

Everything except the GPU counters comes from `/proc` and `/sys`, so a reading
is cheap. One poll costs about 200 ms, almost all of it the single
`nvidia-smi --query-gpu` call, which is why the interval is configurable and the
bar poll is slower than the panel's.

| Figure | Source |
|---|---|
| CPU usage | `/proc/stat` delta against the previous poll, kept in `$XDG_RUNTIME_DIR/Hasee-HBE6S-Control-Center-$UID/cpu.stat` |
| CPU temperature | `coretemp` / `k10temp` / `zenpower` / `cpu_thermal` `temp1_input`, else the hottest non-storage hwmon chip |
| GPU | `nvidia-smi` (usage, temp, fan %, power, VRAM); AMD via `gpu_busy_percent` in sysfs; a name-only section for anything else |
| Fan | the fastest `fan*_input` in `/sys/class/hwmon`, else the ThinkPad ACPI fan, else both embedded-controller fans (below) |
| Memory | `/proc/meminfo` — usage, available, cached, and swap |
| Load | `/proc/loadavg` |
| Disk | `/proc/diskstats` sector counters for whole drives (`nvme*n*`, `sd*`, `vd*`, `mmcblk*`) over the poll interval, one row per drive; `df -P` and `/proc/mounts` for the root filesystem and one row per real filesystem |
| Network | `/proc/net/dev` byte counters summed over non-virtual interfaces, over the poll interval; the busiest one is reported as the interface |
| Processes | one pass over `/proc/<pid>/stat`, `statm` / `status` for every pid; CPU is the jiffy delta over the poll interval, and the table shows the busiest dozen |

A figure the machine cannot report is `null`, and the widget omits that row, so
`nvidia-smi` answering `N/A` for fan speed never becomes a number. Every block
and every field is nullable on its own:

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

Disk and network rates are deltas against the previous poll; the counters (and
the process-table jiffies) live in the widget's per-user runtime directory under
`$XDG_RUNTIME_DIR`, and a cold or stale cache costs one extra 250 ms sample
instead of a missing row. `disk.usage` is the root filesystem, and `net.iface`
is empty when no physical interface carried traffic. Read/write are MB/s, and
the panel prints network rates in KB/s, or in MB/s once the figure passes
1024 KB/s.

The collection is read-only: `sysstat` only reads `/proc`, `/sys` and runs `df`;
nothing it does changes the machine.

### Ending a process

The 结束 / End button on the Processes page runs `proc-kill`, never a signal sent
straight from QML. It sends `SIGTERM` and escalates to `SIGKILL` only if the
process is still there after about three seconds. It refuses PID 1, kernel
threads (they have no command line to read) and any process owned by another
user, and it exits non-zero with a message the panel can show instead of leaving
a half-done kill.

## EC bridge: fan speeds and the vendor control center

Some notebooks — this one, a Hasee HBE6S with an i9-13900HX — have no fan hwmon
node and no ACPI fan interface. Everything lives behind the embedded
controller's mailbox at I/O ports **0x6C (selector)** and **0x68 (command /
response)**. That is the same interface the vendor's Windows *Control Center*
(`ControlCenter_Installer_2_3_0_0.exe`, decompiled locally with `innoextract` +
`ilspycmd`) drives through its `WTIOportDrv.sys` port driver, and the command
bytes below come from its `ECManager.cs`:

| selector | command | meaning |
|---|---|---|
| `0xDE` | `1` / `2` / `3` | set thermal mode: office / gaming / turbo |
| `0xDE` | `17` | read thermal mode |
| `0xDE` | `5` | read power source (3 = adapter) |
| `0xDE` | `14` / `15` | fan full speed on / off |
| `0xDE` | `16` | read fan-full state (1 on, 2 off) |
| `0xDE` | `10` / `11` | charge-while-off (AOU) on / off |
| `0xDE` | `12` | read AOU state (17 on, 16 off) |
| `0xD5` | `24` / `25` | CPU fan tachometer, low / high byte |
| `0xD5` | `22` / `23` | GPU fan tachometer, low / high byte |
| `0xDD` | `32` / `35` | CPU / GPU temperature, °C |

The ports need root, so one small service owns them and the widget never asks
for a privilege:

```bash
sudo ~/.config/omarchy/plugins/Hasee-HBE6S-Control-Center/service/install-fan-reader
```

| Path | Mode | Purpose |
|---|---|---|
| `/usr/local/libexec/Hasee-HBE6S-Control-Center/ec-bridge` | root 0755 | reads the state every 1.5 s and performs a fixed table of sixteen action names — nine hardware actions on the EC mailbox plus seven keyboard-lighting commands — and validated lighting requests |
| `/etc/systemd/system/Hasee-HBE6S-Control-Center-fan.service` | root 0644 | runs it, restarts if it dies |
| `/run/Hasee-HBE6S-Control-Center/state` | 0644 | the JSON the widget reads (fan, mode, power, switches, GPU offsets, lighting zones, `blocked` / `disabled`) |
| /run/user/\*/Hasee-HBE6S-Control-Center/cmd | user 0700 | inbox: most actions are a **file name** (`mode-2`, `fanfull-on`, …); lighting values arrive as `light.json` |

Design notes:

- **No sudoers rule, no password at click time.** Actions travel as file names
  from a user-owned inbox into a fixed lookup table — no content is parsed, no
  shell is involved, so the root daemon can only ever do those sixteen actions.
  Lighting is the one content-carrying request: `light.json` is validated field
  by field and range by range before any value reaches the controller, and a
  request outside those ranges is dropped.
- The daemon verifies a mode change by reading it back, the way the vendor app
  does, and keeps publishing the last good state if the EC is momentarily busy.
- `EC 0x0A` bit 5 is the fan-full-speed latch (`0x20` = maximum cooling); the
  panel shows it as `· 强冷` / `· auto` next to each fan.
- Fan **roles** come from the command interface, so the rows read `CPU fan` and
  `GPU fan` instead of `Fan 1` / `Fan 2`.

### Feature map

| Vendor feature | Here |
|---|---|
| Thermal modes: 办公 / 游戏 / 狂暴 | ✅ panel buttons, EC read-back, 狂暴 gated on the adapter |
| Fan full speed | ✅ switch (measured 2990 → 7300 rpm) |
| Charge while off (AOU) | ✅ switch — powers the right-hand USB port while the machine is off; it does not affect charging while the machine is on |
| GPU overclock (OC mode) | ✅ +100 MHz core / +400 MHz memory through NVML, the same values as `NvSetOC`, read back |
| CPU / GPU fan speeds, CPU / GPU temperatures, power source | ✅ panel |
| CPU package power, core frequency, PL1/PL2, turbo state | ✅ panel — see "CPU detail" below |
| Battery status | ✅ charge, state, discharge rate, health (full ÷ design), cycles |
| Display modes 标准 / 护眼 / 夜间 | ✅ colour temperature through Omarchy's night light (6500 / 5000 / 3500 K) |
| One-key screen off | ✅ `hyprctl dispatch dpms off` |
| Keyboard / side RGB (UI), Logo RGB (low-level) | ✅ keyboard tab exposes keyboard / left / right with a single on/off toggle, eight effects, three brightness steps and six colours; low-level `light-set` can still address Logo as zone 3 via `01 C0` / `03 C0` |
| Windows-key lock, keyboard light always on | ✅ keyboard tab toggles — one `07 C0` / `08 C0` report each, remembered because there is no read command |

### Keyboard lighting: restored, behind hard rails

The vendor's lighting protocol lives on the keyboard controller's vendor HID
collection (`mcucontrol.dll` imports `HID.DLL`, not the port driver), not on the
EC mailbox. The bridge discovers it from sysfs (VID `1A2C`, PID `1512`, vendor
usage page `0xFF00`, a 64-byte output report with report ID 0), so discovery
does no device I/O and the first report is the first write.

Only five reports exist in the code, and nothing else can be sent:

| Report | Meaning |
|---|---|
| `01 C0` | zone power mask, used by `CloseLight` / `OpenLight` |
| `03 C0` | set one zone's effect, brightness, speed, orientation and colour |
| `03 E0` | read one zone back (the reply the panel renders) |
| `07 C0` | Windows-key lock on / off — one report, remembered, no read command |
| `08 C0` | keyboard-light-always-on timeout (vendor value `0` = always, `30` = default) — one report, remembered |

The rails around them:

- **The keyboard page's config survives a reboot.** The keyboard controller
  forgets everything at power-off, and `/run` is wiped at boot, so every
  successful lighting set, master on/off, keyboard-light-always-on and
  Win-key-lock change is also written to
  `/var/lib/Hasee-HBE6S-Control-Center/lighting.json`. When the bridge starts it
  replays that file once: closed zones stay closed, the rest come back with
  their last effect, brightness, speed and colour. The per-zone effect slot
  (`light-effects.json`) moved to the same directory, with a one-time migration
  from the old location under `/run`.
- One report at a time, at least **0.4 s** apart, and never retried.
- Zones are read only on demand — when the keyboard tab is selected or when the
  read button is pressed. After a set, the bridge updates its own state
  optimistically and skips the read-back, because close/open, RGB set and a
  four-zone read-back would be five paced HID reports (about 2 s), which made
  the next click wait 3–5 s. Use the read button for authoritative state.
- The first `OSError`, missing device, or missing reply **latches the interface
  for the life of the process**. The bridge stops writing for good and publishes
  `lighting.blocked` (a short reason string, `null` when healthy) next to
  `lighting.disabled` (bool). The panel shows that reason in red instead of
  pretending a click worked; restarting the bridge service clears the latch and
  tries once more.
- `/run/Hasee-HBE6S-Control-Center/lighting-off` is a hard kill switch: while that marker
  file exists the bridge refuses every lighting request and publishes
  `"disabled": true`. `sudo touch /run/Hasee-HBE6S-Control-Center/lighting-off` to set
  it, `sudo rm` to take it away; everything outside lighting keeps working.

The four-area keyboard parameters report is deliberately **retired**. Sending
`0B C0` twice wedged the controller's interrupt-out endpoint hard enough
(`ETIMEDOUT`, then the device dropped off the USB bus with `error -71`) that
only a cold power cycle brought it back. It is not sent, and there is no
four-area UI.

So the worst case is now bounded: a paced, single, whitelisted report; if it
fails the bridge latches and says so in the panel, rather than hammering the
controller. The report layouts remain in the decompiled sources
(`ECManager.cs`, and the `mcucontrol.dll` disassembly) as read-only material.

### What the three thermal modes actually do

Measured on this machine (12-thread CPU load, 35 s per mode, readings from the
EC bridge):

| Mode | EC value | CPU temp under load | CPU / GPU fan | Character |
|---|---|---|---|---|
| 办公 / Office | `1` | 78 → 84 °C | ~2580 rpm | quiet; the curve barely ramps, so sustained load runs hot and ends up thermal-throttling |
| 游戏 / Gaming | `2` | 86 °C | ~4610 rpm | balanced; fans clearly ramp, temperature settles |
| 狂暴 / Turbo | `3` | 85 °C | ~5700 rpm | loudest, most airflow; the vendor refuses it on battery (needs the adapter) |

It is **not** a power-wall difference: RAPL reads `PL1 = 105 W / PL2 = 157 W`
and the NVIDIA limit reads 90 W in all three modes. What changes is

- the EC's fan curve: EC `0x08` / `0x0B` hold the mode number, and `0xCA` moves
  `0x5B → 0x5E → 0x60` with the mode (curve/duty ceiling), and
- whatever the EC enforces internally, which the OS cannot see as a RAPL limit.

Practical notes: Office is the wrong mode for anything sustained (hotter than
Gaming because the fans are held back); Turbo only makes sense on the adapter.
A real custom fan curve is not possible: the firmware exposes no duty control,
and the only documented knob is the mode (which *is* the curve selection).

### CPU detail: power, frequency, limits, turbo

The processor block also shows, refreshed with everything else:

| Row | Source |
|---|---|
| 封装功耗 / Package power | RAPL `energy_uj` integrated over the poll interval. That file is root-only, so the **bridge** reads it and publishes the watts; the widget itself still needs no privilege. |
| 频率 / Frequency | mean of `cpu*/cpufreq/scaling_cur_freq`, plus the highest `cpuinfo_max_freq` |
| 功耗墙 / Power limits | RAPL `constraint_0` (PL1) and `constraint_1` (PL2), in watts |
| 睿频 / Turbo | `intel_pstate/no_turbo` and `max_perf_pct` |

The first poll after a start has no package-power reading (it needs two samples
of the energy counter), and a wrapped counter is treated as unmeasured rather
than as a huge number.

### Deliberately not ported

| Vendor feature | Why |
|---|---|
| MUX switch (独显直连 / 集显模式) | `SysInfo.dll` writes BIOS NVRAM through the vendor driver. Omarchy already switches MUX through `supergfxctl` on firmware that supports it. |
| SAGV, LCD 24/18-bit, S0ix | BIOS NVRAM settings, same reason — writing unknown UEFI variables is how a laptop stops booting. |
| Four-area per-key effects (`SetKbdFourAreas`) | the `0B C0` report that carries them is retired (see above), so it is neither sent nor given a UI; the per-zone editor covers the same ground with far less surface |

Until the bridge is installed, the panel says the tachometer lives in the EC and
offers the installer, instead of claiming the machine has no fan sensor. The
fan rows on the Overview page carry the install / remove button, and the same
actions are available over IPC:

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

The same actions as file names in the bridge's inbox, without going through the
widget (`ec-command <name>`, and every name below is in the bridge's table):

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

Zones are `0` keyboard, `1` left side, `2` right side, `3` Logo (low-level only; not shown in the UI). Effects are `0`
常亮, `1` 钟摆, `2` 清风, `3` 海浪, `4` 呼吸, `5` 跃动, `6` 彩虹, `7` 流光.
`light-set` only shape-checks the request and gives the shell a usage message;
the bridge re-validates every field and range before sending a report.

## Tests

```bash
./sysstat --self-test        # injected GPU records, EC fixtures, bridge state, ec-command, disk / network / process samples, markup
node test/model.js           # payload validation, nullability, roles, control-center, lighting, disk / memory / process rows, markup
python3 ec-bridge --self-test    # port and HID protocols, the whitelist, report pacing, retired reports, light-request validation, published JSON
test/proc-kill.sh            # SIGTERM → SIGKILL, the PID 1 / kernel-thread / other-user refusals, and --check
```

The bridge's self-test swaps the port layer for a fake, so the protocol is
covered without root and without touching the real EC. `test/proc-kill.sh` runs
against processes it starts itself and cleans them up, so it needs no root
either.

## Notes

- A GPU model name comes from the machine, so it goes through `Model.plain()`
  before any `Text` or tooltip sees it, and every text sink in the panel is
  `Text.PlainText`.
- The widget itself needs no privilege: the files it writes are the CPU, disk,
  network and process-table counter caches under `$XDG_RUNTIME_DIR`, plus file
  names in your own inbox. Hardware changes only happen through the root
  bridge's fixed table (EC mailbox, NVML offsets), the keyboard controller's
  four permitted reports, or Omarchy's own night light.