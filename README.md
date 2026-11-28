# System Monitor

An Omarchy shell bar widget for the machine itself: CPU and GPU usage and
temperature in the bar, and the rest of the picture — fan speed, video memory,
power draw, load average, memory, disk I/O, network throughput, the vendor
control center and keyboard lighting — in the panel behind it.

The panel is paged into eight tabs — 处理器 / 显卡 / 内存 / 磁盘 / 网络 / 键盘 /
电源 / 控制 (CPU / GPU / Memory / Disk / Network / Keyboard / Power / Control in
English) — two rows of four, so one page fits a laptop screen instead of one
long scroll.

```
CPU 12% 61°   GPU 45% 49°      ← the bar
```

```
System status                                           12%   ← click the bar
───────────────────────────────────────────────────────────────
处理器  显卡  内存  磁盘
网络    键盘  电源  控制
───────────────────────────────────────────────────────────────
处理器
Usage                                    12%              ▓▓▓░░░░░░
Temperature                              61 °C            ▓▓▓▓▓▓░░░
Load average                          1.50  1.20  1.00
Threads                                  32
───────────────────────────────────────────────────────────────
Graphics            NVIDIA GeForce RTX 4060 Laptop GPU
Usage                                    45%              ▓▓▓▓░░░░░
Temperature                              49 °C            ▓▓▓▓░░░░░
Video memory                         2226 / 8188 MB      ▓░░░░░░░░
Power draw                              7.5 W
───────────────────────────────────────────────────────────────
Fan
Fan 1                              1450 rpm · auto
Fan 2                               980 rpm · auto
```

| Tab | Page |
|---|---|
| 处理器 / CPU | CPU usage, temperature, load, threads, package power, frequency, power limits and turbo state; the fan rows |
| 显卡 / GPU | the card's name, usage, temperature, VRAM and power draw |
| 内存 / Memory | memory usage, and used / total GB when the kernel reports them |
| 磁盘 / Disk | root filesystem usage (percent, used / total GB) and read / write throughput |
| 网络 / Network | download / upload throughput and the busiest interface |
| 键盘 / Keyboard | keyboard lighting: zone (keyboard, logo, left side, right side), eight effects, three brightness steps, six colours plus off, the Win-key-lock and keyboard-light-always-on switches, a blocked-controller notice, and a button to read the zones back |
| 电源 / Power | battery charge, state, discharge rate, health, cycles |
| 控制 / Control | thermal modes, fan full speed, charge-while-off (AOU), GPU overclock, power source; display modes and screen off |

## Using it

- Left click opens the panel; click a tab to page it. Opening the panel, or the
  keyboard tab, also asks the bridge to read the current lighting zones — every
  read there is a report to the keyboard controller, so it is never polled in
  the background.
- Right click refreshes now. `r` refreshes from the keyboard, Escape closes, Tab
  moves to the next panel in the same bar section.
- The card is 430 px wide and as tall as the screen allows; when the content of
  a page is taller than that (short laptop panels), it scrolls — mouse wheel,
  `j` / `k`, or the arrow keys — and a small ↕ appears in the corner while it
  can.
- `omarchy-shell zsh.system-monitor toggle` opens it from a keybinding.
- Bars on other monitors follow a refresh; only the panel refreshes faster
  (twice the interval) because that is the only time someone is reading it.

## Settings

Both live in the widget's entry in `~/.config/omarchy/shell.json` (or the
Settings app's bar widget page):

| Key | Default | Meaning |
|---|---|---|
| `refreshIntervalSec` | `3` | Poll interval, 1–60 s. |
| `barFigures` | `both` | `both`, `usage`, or `temperature`. The panel always shows everything. |

```bash
omarchy bar set zsh.system-monitor refreshIntervalSec 5
omarchy bar set zsh.system-monitor barFigures temperature
```

## What it reads

Everything except the GPU counters comes from `/proc` and `/sys`, so a reading
is cheap. One poll costs about 200 ms, almost all of it the single
`nvidia-smi --query-gpu` call, which is why the interval is configurable and the
bar poll is slower than the panel's.

| Figure | Source |
|---|---|
| CPU usage | `/proc/stat` delta against the previous poll, kept in `$XDG_RUNTIME_DIR/zsh.system-monitor-$UID/cpu.stat` |
| CPU temperature | `coretemp` / `k10temp` / `zenpower` / `cpu_thermal` `temp1_input`, else the hottest non-storage hwmon chip |
| GPU | `nvidia-smi` (usage, temp, fan %, power, VRAM); AMD via `gpu_busy_percent` in sysfs; a name-only section for anything else |
| Fan | the fastest `fan*_input` in `/sys/class/hwmon`, else the ThinkPad ACPI fan, else both embedded-controller fans (below) |
| Memory | `/proc/meminfo` |
| Load | `/proc/loadavg` |
| Disk | `/proc/diskstats` sector counters for whole drives (`nvme*n*`, `sd*`, `vd*`, `mmcblk*`) over the poll interval, plus `df -P -BM /` for the root filesystem's use percentage and sizes |
| Network | `/proc/net/dev` byte counters summed over non-virtual interfaces, over the poll interval; the busiest one is reported as the interface |

A figure the machine cannot report is `null`, and the widget omits that row, so
`nvidia-smi` answering `N/A` for fan speed never becomes a number. That holds
for the two newer top-level objects too — each field is nullable on its own:

```json
"disk": { "readMb": 1.8, "writeMb": 0.4, "usage": 41, "usedGb": 188.4, "totalGb": 476.9 },
"net":  { "rxKb": 312.5, "txKb": 44.0, "iface": "wlan0" }
```

Disk and network rates are deltas against the previous poll, whose counters live
in `$XDG_RUNTIME_DIR/zsh.system-monitor/disk.rate` and `net.rate`; a cold or stale
cache costs one extra 250 ms sample instead of a missing row. `disk.usage` is the
root filesystem, and `net.iface` is empty when no physical interface carried
traffic. Read/write are MB/s, and the panel prints network rates in KB/s, or in
MB/s once the figure passes 1024 KB/s.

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
sudo ~/.config/omarchy/plugins/zsh.system-monitor/install-fan-reader
```

| Path | Mode | Purpose |
|---|---|---|
| `/usr/local/libexec/zsh-system-monitor/ec-bridge` | root 0755 | reads the state every 1.5 s and performs a fixed table of sixteen actions, plus validated lighting requests |
| `/etc/systemd/system/zsh-system-monitor-fan.service` | root 0644 | runs it, restarts if it dies |
| `/run/zsh-system-monitor/state` | 0644 | the JSON the widget reads (fan, mode, power, switches, GPU offsets, lighting zones, `blocked` / `disabled`) |
| /run/user/\*/zsh-system-monitor/cmd | user 0700 | inbox: most actions are a **file name** (`mode-2`, `fanfull-on`, …); lighting values arrive as `light.json` |

Design notes:

- **No sudoers rule, no password at click time.** Actions travel as file names
  from a user-owned inbox into a fixed lookup table — no content is parsed, no
  shell is involved, so the root daemon can only ever do those sixteen things.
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
| Fan full speed | ✅ switch (measured 2990 → 7310 rpm) |
| Charge while off (AOU) | ✅ switch — powers the right-hand USB port while the machine is off; it does not affect charging while the machine is on |
| GPU overclock (OC mode) | ✅ +100 MHz core / +400 MHz memory through NVML, the same values as `NvSetOC`, read back |
| CPU / GPU fan speeds, CPU / GPU temperatures, power source | ✅ panel |
| CPU package power, core frequency, PL1/PL2, turbo state | ✅ panel — see "CPU detail" below |
| Battery status | ✅ charge, state, discharge rate, health (full ÷ design), cycles |
| Display modes 标准 / 护眼 / 夜间 | ✅ colour temperature through Omarchy's night light (6500 / 5000 / 3500 K) |
| One-key screen off | ✅ `hyprctl dispatch dpms off` |
| Keyboard / logo / side RGB, effects, brightness, colours, on/off | ✅ keyboard tab — four zones, eight effects, three brightness steps, colours; only `03 C0` / `03 E0` on the wire |
| Windows-key lock, keyboard light always on | ✅ keyboard tab toggles — one `07 C0` / `08 C0` report each, remembered because there is no read command |

### Keyboard lighting: restored, behind hard rails

The vendor's lighting protocol lives on the keyboard controller's vendor HID
collection (`mcucontrol.dll` imports `HID.DLL`, not the port driver), not on the
EC mailbox. The bridge discovers it from sysfs (VID `1A2C`, PID `1512`, vendor
usage page `0xFF00`, a 64-byte output report with report ID 0), so discovery
does no device I/O and the first report is the first write.

Only four reports exist in the code, and nothing else can be sent:

| Report | Meaning |
|---|---|
| `03 C0` | set one zone's effect, brightness, speed, orientation and colour |
| `03 E0` | read one zone back (the reply the panel renders) |
| `07 C0` | Windows-key lock on / off — one report, remembered, no read command |
| `08 C0` | keyboard-light-always-on timeout (vendor value `0` = always, `30` = default) — one report, remembered |

The rails around them:

- One report at a time, at least **0.4 s** apart, and never retried.
- Zones are read only on demand — when the panel opens, when the keyboard tab is
  clicked, when the read button is pressed, and once right after a set — never on
  a timer. Every read is also a report.
- The first `OSError`, missing device, or missing reply **latches the interface
  for the life of the process**. The bridge stops writing for good and publishes
  `lighting.blocked` (a short reason string, `null` when healthy) next to
  `lighting.disabled` (bool). The panel shows that reason in red instead of
  pretending a click worked; restarting the bridge service clears the latch and
  tries once more.
- `/run/zsh-system-monitor/lighting-off` is a hard kill switch: while that marker
  file exists the bridge refuses every lighting request and publishes
  `"disabled": true`. `sudo touch /run/zsh-system-monitor/lighting-off` to set
  it, `sudo rm` to take it away; everything outside lighting keeps working.

Two reports from the vendor app were deliberately **retired**: neither exists
in the code and neither has a command name (the self-test asserts the power word
is gone, along with the controller reset, and that the remaining reports are
paced):

- **`01 C0`, the 16-bit power word.** It never changed anything on this
  firmware. On/off is done by writing brightness 0 (or a usable brightness) to
  each zone's remembered effect slot through `03 C0`, which is the one path
  measured to actually turn the strips dark.
- **`0B C0`, the four-area keyboard parameters.** Sending it twice wedged the
  controller's interrupt-out endpoint hard enough (`ETIMEDOUT`, then the device
  dropped off the USB bus with `error -71`) that only a cold power cycle brought
  it back. It is not sent, and there is no four-area UI.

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
| The `01 C0` lighting power word | retired — it never changed anything on this firmware; brightness through `03 C0` is the working path |

Until the bridge is installed, the panel says the tachometer lives in the EC and
offers the installer, instead of claiming the machine has no fan sensor. The
fan section and the control-center section both carry the install / remove
button, and the same actions are available over IPC:

```bash
omarchy-shell zsh.system-monitor installReader       # install the bridge
omarchy-shell zsh.system-monitor uninstallReader     # remove it
omarchy-shell zsh.system-monitor setMode 2           # 1 office, 2 gaming, 3 turbo
omarchy-shell zsh.system-monitor fanFull true
omarchy-shell zsh.system-monitor aou true           # right-hand USB port while off
omarchy-shell zsh.system-monitor oc true            # GPU clock offsets
omarchy-shell zsh.system-monitor displayMode night  # standard | eye | night
omarchy-shell zsh.system-monitor screenOff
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

Zones are `0` keyboard, `1` logo, `2` left side, `3` right side. Effects are `0`
常亮, `1` 钟摆, `2` 清风, `3` 海浪, `4` 呼吸, `5` 跃动, `6` 彩虹, `7` 流光.
`light-set` only shape-checks the request and gives the shell a usage message;
the bridge re-validates every field and range before sending a report.

## Tests

```bash
./sysstat --self-test      # injected GPU records, EC fixtures, bridge state, ec-command, markup
node test/model.js         # payload validation, roles, control-center and lighting fields, markup
python3 ec-bridge --self-test   # port and HID protocols, the whitelist, report pacing, retired reports, light-request validation, published JSON
```

The bridge's self-test swaps the port layer for a fake, so the protocol is
covered without root and without touching the real EC.

## Notes

- A GPU model name comes from the machine, so it goes through `Model.plain()`
  before any `Text` or tooltip sees it, and every text sink in the panel is
  `Text.PlainText`.
- The widget itself needs no privilege: the files it writes are the CPU, disk
  and network counter caches under `$XDG_RUNTIME_DIR`, plus file names in your
  own inbox. Hardware changes only happen through the root bridge's fixed table
  (EC mailbox, NVML offsets), the keyboard controller's four permitted reports,
  or Omarchy's own night light.