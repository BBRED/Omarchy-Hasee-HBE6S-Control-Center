# System Monitor

An Omarchy shell bar widget for the machine itself: CPU and GPU usage and
temperature in the bar, and the rest of the picture — fan speed, video memory,
power draw, load average, memory — in the panel behind it.

```
CPU 12% 61°   GPU 45% 49°      ← the bar
```

```
System status                                           12%   ← click the bar
───────────────────────────────────────────────────────────────
Processor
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
───────────────────────────────────────────────────────────────
Memory
Usage                                    68%              ▓▓▓▓▓▓░░░
```

## Using it

- Left click opens the panel. Right click refreshes now. `r` refreshes from the
  keyboard, Escape closes, Tab moves to the next panel in the same bar section.
- The card is 430 px wide and as tall as the screen allows; when the content is
  taller than that (short laptop panels), it scrolls — mouse wheel, `j` / `k`,
  or the arrow keys — and a small ↕ appears in the corner while it can.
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

A figure the machine cannot report is `null`, and the widget omits that row, so
`nvidia-smi` answering `N/A` for fan speed never becomes a number.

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
| `/usr/local/libexec/zsh-system-monitor/ec-bridge` | root 0755 | reads the state every 1.5 s and performs a fixed table of nine actions |
| `/etc/systemd/system/zsh-system-monitor-fan.service` | root 0644 | runs it, restarts if it dies |
| `/run/zsh-system-monitor/state` | 0644 | the JSON the widget reads (fan, mode, power, switches, GPU offsets, lighting zones) |
| /run/user/\*/zsh-system-monitor/cmd | user 0700 | inbox: an action is a **file name** (`mode-2`, `fanfull-on`, …) |

Design notes:

- **No sudoers rule, no password at click time.** Actions travel as file names
  from a user-owned inbox into a fixed lookup table — no content is parsed, no
  shell is involved, so the root daemon can only ever do those nine things.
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
| Keyboard / logo / side RGB, effects, brightness, colours, on/off | ❌ **removed** — see below |
| Windows-key lock, keyboard light always on | ❌ **removed** — same HID path |

### Why the lighting path was removed

The vendor's lighting protocol lives on the keyboard controller's vendor HID
collection (`mcucontrol.dll` imports `HID.DLL`, not the port driver). On this
machine, writing to it does two things I could not make safe:

- The interrupt-out endpoint stalls (`ETIMEDOUT`), and further writes fail.
- The device then drops off the USB bus (`error -71`, "device not accepting
  address"), and only a full power cycle brings it back.

Both happened while bringing the feature up, so the HID lighting path is not
shipped: no lighting state is published, the bridge never opens that
interface, and there is no lighting section in the panel. Everything that
lives on the EC mailbox (thermal modes, fan speed and full-speed, AOU, power
source, temperatures) and the NVML/NVIDIA-side and Wayland-native features
stay.

If you want to experiment with the protocol yourself, the report layouts are
in the decompiled sources (`ECManager.cs`, and the `mcucontrol.dll`
disassembly), but treat them as read-only material on this hardware.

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
| Four-area per-key effects (`SetKbdFourAreas`) | implemented in the protocol table above but not given a UI; the per-zone editor covers the same ground with far less surface |

Until the bridge is installed, the panel says the tachometer lives in the EC and
offers the installer, instead of claiming the machine has no fan sensor. The
fan section and the control-center section both carry the install / remove
button, and the same actions are available over IPC:

```bash
omarchy-shell zsh.system-monitor installReader      # install / remove the bridge
omarchy-shell zsh.system-monitor setMode 2           # 1 office, 2 gaming, 3 turbo
omarchy-shell zsh.system-monitor fanFull true
omarchy-shell zsh.system-monitor aou true
omarchy-shell zsh.system-monitor oc true          # GPU clock offsets
omarchy-shell zsh.system-monitor wcharge true
omarchy-shell zsh.system-monitor displayMode night   # standard | eye | night

# lighting: light-set <zone|all> <effect 0-7> <brightness> <r> <g> <b> [speed]
./light-set 0 6 128 255 0 0 3          # keyboard, rainbow, mid, red
./light-set off 0                      # keyboard lighting off
```

## Tests

```bash
./sysstat --self-test      # injected GPU records, EC fixtures, bridge state, ec-command, markup
node test/model.js         # payload validation, roles, control-center fields, markup
python3 ec-bridge --self-test   # port + HID protocols, whitelist, light-request validation, published JSON
```

The bridge's self-test swaps the port layer for a fake, so the protocol is
covered without root and without touching the real EC.

## Notes

- A GPU model name comes from the machine, so it goes through `Model.plain()`
  before any `Text` or tooltip sees it, and every text sink in the panel is
  `Text.PlainText`.
- Nothing here is written to the machine: the only files touched are the one
  CPU-counter cache file under `$XDG_RUNTIME_DIR`.