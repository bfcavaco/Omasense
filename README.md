# Monitux

A system monitor that lives on the desktop of every monitor, as a plugin for
the [Omarchy](https://omarchy.org) shell. It sits on the layer between the
wallpaper and your windows, follows the current Omarchy theme live, and draws
everything with smooth, GPU-rendered charts.

- **CPU**: total load gauge, scrolling history, per-core bars, frequency, load average, processes and threads
- **GPU**: utilisation, frequency, power, temperature and memory (Apple Silicon via the Asahi `agx_stats`, AMD via sysfs, NVIDIA via `nvidia-smi`)
- **Memory**: RAM and cache, swap, history
- **Network**: download / upload speeds with a shared-scale chart, address, gateway, latency to the internet, every interface
- **Storage**: read / write throughput and usage of each mounted filesystem
- **Sensors**: fans, system power, every hwmon temperature
- **Processes**: the busiest processes by CPU, with memory
- **Services**: running system and user units, failed units highlighted

Pick the refresh cadence (500 ms, 1 s, 2 s, 5 s, 10 s) and which side of the
screen it sits on straight from the overview card. Two columns fill the whole
height the screen leaves free: the line charts grow to take the spare height,
and the processes and services lists show as many rows as fit.

## Install

```bash
omarchy plugin add https://github.com/bfcavaco/Monitux.git --enable
```

For frosted glass behind the cards, add a Hyprland layer rule (Lua config):

```lua
hl.layer_rule({
  match = { namespace = "^bfcavaco-monitux$" },
  blur = true,
  ignore_alpha = 0.05,
  no_anim = true,
  animation = "none",
})
```

Needs `python3` (standard library only), `systemctl` and `ip`.

## Settings

`~/.config/monitux/settings.json`, written by the controls on the overview card
and re-read live when edited by hand:

```json
{
  "interval": 5,
  "side": "right",
  "ping": "1.1.1.1",
  "screens": [],
  "compact": false
}
```

| key | meaning |
|-----|---------|
| `interval` | seconds between samples: 0.5, 1, 2, 5 (default) or 10 |
| `side` | `"right"` or `"left"` |
| `ping` | host pinged every 10 s for the latency figure; `""` or `"off"` turns the ping off |
| `screens` | output names to show on, e.g. `["DP-1"]`; empty means every monitor |
| `compact` | do not stretch to the screen height: fewer processes, no service list |

## Privacy and network

All figures come from `/proc`, `/sys`, `systemctl` and `ip` on your own
machine. The only network traffic is one ICMP ping every 10 seconds to the
`ping` host (default `1.1.1.1`), which you can turn off.

## How it works

`collector.py` samples the machine once per tick and prints one JSON line.
`Monitux.qml` runs a single collector for the whole shell, keeps the history,
and opens one `DesktopPanel` layer surface per screen, all bound to the same
data, so three monitors cost one collector.

## License

MIT
