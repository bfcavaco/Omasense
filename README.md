# Omasense

A system monitor that lives on the desktop of every monitor, as a plugin for
the [Omarchy](https://omarchy.org) shell. It sits on the layer between the
wallpaper and your windows, follows the current Omarchy theme live, and draws
everything with smooth, GPU-rendered charts.

- **CPU**: total load gauge, scrolling history, per-core bars, performance and efficiency cores apart (load and clock), time spent in the kernel and waiting for storage
- **GPU**: utilisation, frequency, power, temperature, memory and its share of RAM, core count on Apple Silicon (Apple Silicon via the Asahi `agx_stats`, AMD via sysfs, NVIDIA via `nvidia-smi`)
- **Memory**: RAM and cache, swap, history
- **Network**: download / upload speeds with a shared-scale chart, address, gateway, latency to the internet, every interface
- **Storage**: read / write throughput and usage of each mounted filesystem
- **Sensors**: fans (the icon spins with the RPM), whole-system power, every hwmon temperature named by its device, coloured from cool to critical
- **Processes**: the busiest processes by CPU, with memory
- **Services**: running system and user units, failed units highlighted

The overview card shows the plugin's version and its buttons: open the window,
switch the side of the screen, and the gear for the settings, where the
refresh cadence (500 ms, 1 s, 2 s, 5 s, 10 s) and the rest are. Two columns fill the whole height the screen leaves
free: the line charts grow to take the spare height, and the processes and
services lists show as many rows as fit. Values glide between samples, so the
dashboard moves continuously instead of stepping once per refresh.

Tested on Apple Silicon (Mac Studio M2 Max) under Asahi Linux. The AMD and
NVIDIA GPU paths and x86 sensors are written but have not been tried on real
hardware yet; reports are welcome.

## Install

```bash
omarchy plugin add https://github.com/bfcavaco/Omasense.git --enable
```

For frosted glass behind the cards, add these Hyprland layer rules to
`~/.config/hypr/looknfeel.lua`. The second one is the panel with blur turned
off in its settings:

```lua
hl.layer_rule({
  match = { namespace = "^bfcavaco-omasense$" },
  blur = true,
  ignore_alpha = 0.05,
  no_anim = true,
  animation = "none",
})
hl.layer_rule({
  match = { namespace = "^bfcavaco-omasense-clear$" },
  no_anim = true,
  animation = "none",
})
```

Show, hide or toggle it from a terminal or a key binding (the collector stops
while it is hidden):

```bash
omarchy-shell bfcavaco.omasense toggle
```

Needs `python3` (standard library only), `systemctl` and `ip`.

## Settings

`~/.config/omasense/settings.json`, written by the controls on the overview card
and re-read live when edited by hand:

```json
{
  "interval": 5,
  "side": "right",
  "ping": "1.1.1.1",
  "screens": [],
  "compact": false,
  "animations": true,
  "opacity": 0.78,
  "blur": true,
  "autostart": true,
  "hidden": [],
  "updates": true,
  "procSort": "cpu",
  "procSortDesc": false
}
```

| key | meaning |
|-----|---------|
| `interval` | seconds between samples: 0.5, 1, 2, 5 (default) or 10 |
| `side` | `"right"` or `"left"` |
| `ping` | host pinged every 10 s for the latency figure; `""` or `"off"` turns the ping off |
| `screens` | output names to show on, e.g. `["DP-1"]`; empty means every monitor. With more than one monitor, the settings list them to show or hide each (the last one showing stays on) |
| `compact` | do not stretch to the screen height: fewer processes, no service list |
| `animations` | `false` jumps straight to each new value and stops all motion |
| `opacity` | card opacity, 0.2 to 1 (the settings show it as transparency) |
| `blur` | frosted glass behind the cards (needs the layer rules above) |
| `autostart` | `false` starts hidden at login; show it with `omarchy-shell bfcavaco.omasense show` |
| `updates` | check GitHub for a newer version every 6 hours and offer it on the overview card |
| `procSort` | what the processes card sorts by: `"cpu"`, `"mem"` or `"name"`; set by clicking its column icons and kept across restarts |
| `procSortDesc` | with `"name"`, `true` sorts Z to A |
| `hidden` | cards to leave out: `cpu`, `gpu`, `memory`, `network`, `storage`, `sensors`, `processes`, `services` |

## Window

The window button on the overview card (left of the position button) opens
Omasense as an ordinary window: every card in its own tab, plus a process
table. The table lists every process, sorts by any column (click the header,
again to reverse), and searches name, command, user or PID (`/` or Ctrl+F).
Your own processes can be paused (SIGSTOP), resumed (SIGCONT), terminated
(SIGTERM) or force quit (SIGKILL), and every one of these asks for a
confirmation first; other users' and system processes are shown only. The
shell, Hyprland and Omasense itself can't be paused. Each of your rows has
round pause/resume and terminate buttons on its left; P pauses or resumes the
selected process, Delete terminates it and Shift+Delete forces it; Enter
confirms and Esc cancels. Terminating a paused process resumes it so it can
exit. Ctrl+Tab and Ctrl+1–8 switch tabs.

```bash
omarchy-shell bfcavaco.omasense toggleWindow
omarchy-shell bfcavaco.omasense openTab processes
```

## Updates

When a newer version is on GitHub, an update button (a download arrow, in the
theme's accent) appears on the overview card, left of the window button. It
takes the new version from the plugin checkout's own git (fast-forward only,
validated with `omarchy plugin validate`) into
`~/.local/share/omasense/releases/<commit>`, and Omasense reloads itself on
it in place. The plugin folder is never touched, so the shell reloads nothing
else: no blank wallpaper, no bar jumping. A warning sign takes the button's
place if the update could not be applied. `omarchy plugin update` still works
too, but it reloads every plugin.

```bash
omarchy-shell bfcavaco.omasense checkUpdate   # look now
omarchy-shell bfcavaco.omasense updateStatus  # e.g. "available 2"
omarchy-shell bfcavaco.omasense update        # same as the button
omarchy-shell bfcavaco.omasense reload        # load the running version again
```

## Privacy and network

All figures come from `/proc`, `/sys`, `systemctl` and `ip` on your own
machine. The network traffic is:

- one ICMP ping every 10 seconds to the `ping` host (default `1.1.1.1`), which
  you can turn off;
- a `git fetch` of this repository from GitHub 45 seconds after start and
  then every 6 hours, to look for updates; turn it off with "Check for
  updates" in the settings or `"updates": false`.

## How it works

`collector.py` samples the machine once per tick and prints one JSON line.
`Service.qml` runs a single collector for the whole shell, keeps the history,
and opens one `DesktopPanel` layer surface per screen, all bound to the same
data, so three monitors cost one collector. `Omasense.qml`, the entry point,
loads it through a link with a new name in `$XDG_RUNTIME_DIR/omasense-live`
each time the shell loads the plugin: Qt keeps compiled QML by path, so this
is what lets an update run its new code without restarting the shell.

## License

MIT
