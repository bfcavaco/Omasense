#!/usr/bin/env python3
"""Omasense collector.

Reads /proc and /sys once per tick and prints one JSON object per line on
stdout. Every Omasense window on every monitor reads the same stream, so the
machine is sampled once, whatever the number of screens.

Usage: collector.py <interval-seconds, default 5> [ping-host]

Only the Python standard library is used. The only network traffic is one
ICMP ping to ping-host every 10 seconds, and none when ping-host is "" or
"off".
"""

import json
import os
import re
import shutil
import socket
import subprocess
import sys
import threading
import time

# `collector.py [interval] [ping-host]` streams the dashboard sample;
# `collector.py procs [interval]` streams every process, for the window.
MODE = "procs" if len(sys.argv) > 1 and sys.argv[1] == "procs" else "dashboard"
ARGS = sys.argv[2:] if MODE == "procs" else sys.argv[1:]


def _interval(v):
    try:
        return max(0.25, min(60.0, float(v)))
    except ValueError:
        return 5.0


INTERVAL = _interval(ARGS[0]) if ARGS else 5.0
PING_HOST = (ARGS[1] if len(ARGS) > 1 else "1.1.1.1") if MODE == "dashboard" else ""
if PING_HOST in ("", "off", "none"):
    PING_HOST = ""
# A host name or address only: it ends up as an argv entry, never in a shell,
# but there is no reason to pass anything else to ping.
if PING_HOST and not re.fullmatch(r"[A-Za-z0-9.:\-]{1,253}", PING_HOST):
    PING_HOST = ""

CLK_TCK = os.sysconf("SC_CLK_TCK")
NCPU = os.cpu_count() or 1
PAGE = os.sysconf("SC_PAGE_SIZE")
REAL_FS = {"ext2", "ext3", "ext4", "btrfs", "xfs", "f2fs", "vfat", "exfat",
           "ntfs", "ntfs3", "zfs", "bcachefs", "fuseblk", "apfs", "hfsplus"}


def read(path, default=""):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return default


def read_int(path, default=None):
    try:
        return int(read(path).strip())
    except ValueError:
        return default


def clip(text, n=96):
    text = str(text).replace("\n", " ").strip()
    return text if len(text) <= n else text[: n - 1] + "…"


# --------------------------------------------------------------------- static

def static_info():
    model = ""
    for line in read("/proc/cpuinfo").splitlines():
        if line.startswith("model name"):
            model = line.split(":", 1)[1].strip()
            break
    if not model:
        model = read("/sys/firmware/devicetree/base/model").strip("\x00\n ")
    board = read("/sys/firmware/devicetree/base/model").strip("\x00\n ") or \
        read("/sys/class/dmi/id/product_name").strip()
    os_name = ""
    for line in read("/etc/os-release").splitlines():
        if line.startswith("PRETTY_NAME="):
            os_name = line.split("=", 1)[1].strip().strip('"')
    return {
        "host": clip(socket.gethostname(), 64),
        "kernel": clip(os.uname().release, 64),
        "os": clip(os_name, 64),
        "board": clip(board, 64),
        "cpuModel": clip(model, 64),
        "cores": os.cpu_count() or 1,
    }


# ------------------------------------------------------------------------ cpu

def cpu_times():
    out = []
    for line in read("/proc/stat").splitlines():
        if not line.startswith("cpu"):
            break
        parts = line.split()
        vals = [int(x) for x in parts[1:9]]
        idle = vals[3] + vals[4]
        out.append((sum(vals), idle, vals))
    return out


def cpu_clusters():
    """Group CPUs into performance and efficiency cores by their scheduler
    capacity (1024 for the biggest cores). One group on uniform CPUs."""
    base = "/sys/devices/system/cpu"
    caps = {}
    for n in range(os.cpu_count() or 0):
        c = read_int(f"{base}/cpu{n}/cpu_capacity")
        if c:
            caps[n] = c
    if not caps or len(set(caps.values())) < 2:
        return []
    top = max(caps.values())
    p = sorted(n for n, c in caps.items() if c == top)
    e = sorted(n for n, c in caps.items() if c != top)
    return [("P", p), ("E", e)]


def cpu_split(cur, prev):
    """Share of all CPU time spent in programs, in the kernel and waiting for
    storage, from the aggregate /proc/stat line."""
    if not cur or not prev:
        return {"user": 0, "system": 0, "iowait": 0}
    d = [a - b for a, b in zip(cur[0][2], prev[0][2])]
    tot = sum(d)
    if tot <= 0:
        return {"user": 0, "system": 0, "iowait": 0}
    pct = lambda v: round(max(0, v) / tot * 100, 2)
    # user nice system idle iowait irq softirq steal
    return {"user": pct(d[0] + d[1]), "system": pct(d[2] + d[5] + d[6]), "iowait": pct(d[4])}


def cpu_freqs():
    freqs, maxes = [], []
    base = "/sys/devices/system/cpu"
    try:
        names = sorted((n for n in os.listdir(base) if re.fullmatch(r"cpu\d+", n)),
                       key=lambda n: int(n[3:]))
    except OSError:
        names = []
    for n in names:
        f = read_int(f"{base}/{n}/cpufreq/scaling_cur_freq")
        m = read_int(f"{base}/{n}/cpufreq/cpuinfo_max_freq")
        freqs.append(f / 1000 if f else 0)
        if m:
            maxes.append(m / 1000)
    return freqs, (max(maxes) if maxes else 0)


# ------------------------------------------------------------------------ gpu

def asahi_gpu_cores():
    """Active GPU cores on Apple Silicon. The Asahi driver logs them once, at
    probe ("Active cores: 38"), and publishes them nowhere else, so read the
    kernel log of this boot; None when it cannot be read."""
    for cmd in (["journalctl", "-k", "-b", "-o", "cat", "--no-pager", "--grep", "Active cores"],
                ["dmesg"]):
        try:
            out = subprocess.run(cmd, capture_output=True, text=True, timeout=5).stdout
        except (OSError, subprocess.SubprocessError):
            continue
        m = re.findall(r"Active cores:\s*(\d+)", out)
        if m:
            return int(m[-1])
    return None


class Gpu:
    def __init__(self):
        self.cores = None
        self.kind = None
        self.path = None
        self.prev_busy = None
        self.prev_t = None
        self.name = ""
        for card in sorted(os.listdir("/sys/class/drm")) if os.path.isdir("/sys/class/drm") else []:
            if not re.fullmatch(r"card\d+", card):
                continue
            dev = f"/sys/class/drm/{card}/device"
            if os.path.exists(f"{dev}/agx_stats"):
                self.kind, self.path = "agx", dev
                self.name = "Apple GPU"
                model = read("/sys/firmware/devicetree/base/model")
                m = re.search(r"\((M\d[^,)]*)", model)
                if m:
                    self.name = f"Apple {m.group(1)} GPU"
                self.cores = asahi_gpu_cores()
                break
            if os.path.exists(f"{dev}/gpu_busy_percent"):
                self.kind, self.path = "amd", dev
                self.name = "AMD GPU"
                break
        if not self.kind and shutil.which("nvidia-smi"):
            self.kind = "nvidia"
            self.name = "NVIDIA GPU"

    def hwmon(self):
        base = f"{self.path}/hwmon"
        try:
            return f"{base}/{os.listdir(base)[0]}"
        except (OSError, IndexError):
            return None

    def sample(self):
        if self.kind == "agx":
            stats = {}
            for line in read(f"{self.path}/agx_stats").splitlines():
                k, _, v = line.partition(" ")
                try:
                    stats[k] = int(v)
                except ValueError:
                    pass
            now = time.monotonic()
            busy = stats.get("busy_ns")
            util = None
            if busy is not None and self.prev_busy is not None:
                dt = (now - self.prev_t) * 1e9
                if dt > 0:
                    util = max(0.0, min(100.0, (busy - self.prev_busy) / dt * 100))
            self.prev_busy, self.prev_t = busy, now
            raw = stats.get("temperature_raw")
            scale = stats.get("temperature_scale") or 1
            temp = None
            if raw is not None:
                # The SMC reports a fixed-point value: 1/64 °C steps.
                temp = raw / 64 / scale if raw > 400 else raw / scale
            mem = {}
            for line in read(f"{self.path}/gpu_memory").splitlines():
                k, _, v = line.partition(" ")
                try:
                    mem[k] = int(v)
                except ValueError:
                    pass
            return {
                "name": self.name,
                "util": util,
                "freqMhz": (stats.get("requested_frequency_hz") or 0) / 1e6,
                "powerW": (stats.get("power_mw") or 0) / 1000,
                "temp": temp,
                "memUsed": mem.get("user_resident", 0) + mem.get("kernel_resident", 0),
                "memTotal": mem.get("client_limit") or mem.get("limit") or 0,
                "pstate": stats.get("pstate"),
                "cores": self.cores,
            }
        if self.kind == "amd":
            hw = self.hwmon()
            temp = read_int(f"{hw}/temp1_input") if hw else None
            power = read_int(f"{hw}/power1_average") if hw else None
            freq = None
            for line in read(f"{self.path}/pp_dpm_sclk").splitlines():
                if line.strip().endswith("*"):
                    m = re.search(r"(\d+)Mhz", line)
                    freq = int(m.group(1)) if m else None
            return {
                "name": self.name,
                "util": read_int(f"{self.path}/gpu_busy_percent"),
                "freqMhz": freq or 0,
                "powerW": (power or 0) / 1e6,
                "temp": temp / 1000 if temp else None,
                "memUsed": read_int(f"{self.path}/mem_info_vram_used", 0),
                "memTotal": read_int(f"{self.path}/mem_info_vram_total", 0),
            }
        if self.kind == "nvidia":
            try:
                out = subprocess.run(
                    ["nvidia-smi", "--query-gpu=name,utilization.gpu,clocks.gr,power.draw,temperature.gpu,memory.used,memory.total",
                     "--format=csv,noheader,nounits"],
                    capture_output=True, text=True, timeout=2).stdout.splitlines()[0]
                name, util, clk, pw, temp, mu, mt = [x.strip() for x in out.split(",")]

                def num(x):
                    try:
                        return float(x)
                    except ValueError:
                        return 0

                return {"name": clip(name, 48), "util": num(util), "freqMhz": num(clk), "powerW": num(pw),
                        "temp": num(temp), "memUsed": num(mu) * 2**20, "memTotal": num(mt) * 2**20}
            except (OSError, IndexError, ValueError, subprocess.SubprocessError):
                return None
        return None


# --------------------------------------------------------------------- memory

def memory():
    info = {}
    for line in read("/proc/meminfo").splitlines():
        k, _, v = line.partition(":")
        try:
            info[k] = int(v.split()[0]) * 1024
        except (ValueError, IndexError):
            pass
    total = info.get("MemTotal", 0)
    avail = info.get("MemAvailable", 0)
    cached = info.get("Cached", 0) + info.get("SReclaimable", 0) + info.get("Buffers", 0)
    return {
        "total": total,
        "used": max(0, total - avail),
        "available": avail,
        "cached": cached,
        "swapTotal": info.get("SwapTotal", 0),
        "swapUsed": info.get("SwapTotal", 0) - info.get("SwapFree", 0),
        # Memory the kernel holds for itself and cannot give back: its
        # unreclaimable caches, task stacks, page tables, vmalloc and per-CPU
        # areas. No process owns it, so no process row shows it.
        "kernel": sum(info.get(k, 0) for k in ("SUnreclaim", "KernelStack", "PageTables",
                                                "SecPageTables", "VmallocUsed", "Percpu")),
    }


# ---------------------------------------------------------------------- disks

def disks():
    seen = set()
    out = []
    for line in read("/proc/self/mounts").splitlines():
        parts = line.split()
        if len(parts) < 3:
            continue
        dev, mount, fs = parts[0], parts[1].replace("\\040", " "), parts[2]
        if fs not in REAL_FS or dev in seen:
            continue
        if mount.startswith(("/boot/efi", "/snap", "/var/lib/docker")):
            continue
        try:
            st = os.statvfs(mount)
        except OSError:
            continue
        total = st.f_blocks * st.f_frsize
        if total < 256 * 2**20:
            continue
        seen.add(dev)
        free = st.f_bavail * st.f_frsize
        out.append({"mount": clip(mount, 48), "device": clip(dev.rsplit("/", 1)[-1], 32), "fs": fs,
                    "total": total, "used": total - free})
    out.sort(key=lambda d: (d["mount"] != "/", d["mount"]))
    return out[:8]


def physical_disks():
    names = []
    try:
        for n in os.listdir("/sys/block"):
            if n.startswith(("loop", "ram", "zram", "dm-", "md")):
                continue
            if os.path.exists(f"/sys/block/{n}/device") and read_int(f"/sys/block/{n}/size", 0) > 0:
                names.append(n)
    except OSError:
        pass
    return set(names)


def disk_io(names):
    r = w = 0
    for line in read("/proc/diskstats").splitlines():
        p = line.split()
        if len(p) > 9 and p[2] in names:
            r += int(p[5]) * 512
            w += int(p[9]) * 512
    return r, w


# -------------------------------------------------------------------- network

def net_counters():
    out = {}
    for line in read("/proc/net/dev").splitlines()[2:]:
        name, _, rest = line.partition(":")
        name = name.strip()
        if name == "lo":
            continue
        p = rest.split()
        if len(p) >= 9:
            out[name] = (int(p[0]), int(p[8]))
    return out


class NetClock(threading.Thread):
    """Notes when each interface's byte counters move.

    Some drivers (atlantic, the Mac Studio's 10GbE) refresh their counters
    only once a second, in one jump. Bytes over the time between two
    samples then count one jump too many or too few: up to double at a 1 s
    refresh, +50 % at 2 s. Reading /proc/net/dev twenty times a second gives
    when each jump happened (to within 25 ms: halfway between the read
    that saw it and the one before), and the rate is taken between jumps.
    Counters that move continuously change at every read, so for them this
    is the plain rate.
    """

    POLL = 0.05

    def __init__(self):
        super().__init__(daemon=True)
        self.lock = threading.Lock()
        now = time.monotonic()
        # name -> [rx, tx, when rx last moved, when tx last moved]; None
        # until a move has been seen.
        self.state = {n: [rx, tx, None, None] for n, (rx, tx) in net_counters().items()}
        self.polled = now

    def run(self):
        while True:
            time.sleep(self.POLL)
            cur = net_counters()
            read_at = time.monotonic()
            now = (self.polled + read_at) / 2
            self.polled = read_at
            with self.lock:
                for name, (rx, tx) in cur.items():
                    s = self.state.get(name)
                    if s is None:
                        self.state[name] = [rx, tx, None, None]
                        continue
                    if rx != s[0]:
                        s[0], s[2] = rx, now
                    if tx != s[1]:
                        s[1], s[3] = tx, now
                for name in [n for n in self.state if n not in cur]:
                    del self.state[name]

    def snapshot(self):
        with self.lock:
            return {n: list(s) for n, s in self.state.items()}


def counter_rate(v, moved, pv, pmoved, last, dt, now):
    """Bytes per second between the counter's last two observed moves."""
    if v == pv:
        # No jump since the last sample: hold the rate while a jump is
        # still due (a refresh faster than the driver's), else it is idle.
        return last if moved is not None and now - moved < 1.5 else 0.0
    if pmoved is None:
        # No earlier move to measure from: the plain rate over the sample.
        return max(0, v - pv) / dt
    # The first move after a long idle would spread one jump over all of
    # it; no window is longer than the sample's plus one driver period.
    gap = min(max(moved - pmoved, 1e-3), dt + 1.5)
    return max(0, v - pv) / gap


def default_iface():
    for line in read("/proc/net/route").splitlines()[1:]:
        p = line.split()
        if len(p) > 2 and p[1] == "00000000":
            return p[0]
    return ""


def iface_info():
    """Addresses, link state and speed, refreshed slowly."""
    info = {}
    try:
        data = json.loads(subprocess.run(["ip", "-j", "addr"], capture_output=True, text=True, timeout=2).stdout or "[]")
    except (OSError, ValueError, subprocess.SubprocessError):
        data = []
    for it in data:
        name = it.get("ifname", "")
        if not name or name == "lo":
            continue
        v4 = [a.get("local", "") for a in it.get("addr_info", []) if a.get("family") == "inet"]
        v6 = [a.get("local", "") for a in it.get("addr_info", [])
              if a.get("family") == "inet6" and a.get("scope") == "global"]
        speed = read_int(f"/sys/class/net/{name}/speed")
        wireless = os.path.isdir(f"/sys/class/net/{name}/wireless")
        info[name] = {
            "up": it.get("operstate") == "UP",
            "ip": clip(v4[0], 40) if v4 else "",
            "ip6": clip(v6[0], 48) if v6 else "",
            "speed": speed if speed and speed > 0 else None,
            "wireless": wireless,
        }
    return info


def gateway():
    for line in read("/proc/net/route").splitlines()[1:]:
        p = line.split()
        if len(p) > 2 and p[1] == "00000000":
            g = int(p[2], 16)
            return socket.inet_ntoa(g.to_bytes(4, "little"))
    return ""


class Pinger(threading.Thread):
    def __init__(self, host):
        super().__init__(daemon=True)
        self.host = host
        self.ms = None
        self.ok = None

    def run(self):
        while True:
            try:
                out = subprocess.run(["ping", "-n", "-c", "1", "-W", "2", self.host],
                                     capture_output=True, text=True, timeout=4).stdout
                m = re.search(r"time[=<]([\d.]+)", out)
                self.ms = float(m.group(1)) if m else None
                self.ok = m is not None
            except (OSError, subprocess.SubprocessError):
                self.ms, self.ok = None, False
            time.sleep(10)


# ---------------------------------------------------------------- processes

class GpuProcs:
    """Each process's share of the GPU, from the DRM fdinfo counters.

    Drivers that support it (Asahi, amdgpu, i915, xe, msm, panfrost...)
    list, in /proc/<pid>/fdinfo of every open GPU file, the nanoseconds each
    engine has spent on that client: drm-engine-<name>: <ns> ns, with
    drm-engine-capacity-<name> when an engine has several units. A process
    can hold a client in several files (one id, the same numbers), so
    clients count once. Its share is the busiest engine's time over the
    interval. The processes with a GPU file open are looked for every 10 s;
    in between only their fdinfo files are read.
    """

    RESCAN = 10.0

    def __init__(self):
        self.files = {}         # pid -> [fdinfo paths of its DRM files]
        self.scanned = 0.0
        self.prev = {}          # pid -> {engine: ns}
        self.prev_t = None

    def scan(self, pids):
        files = {}
        for pid in pids:
            base = f"/proc/{pid}/fd"
            try:
                fds = os.listdir(base)
            except OSError:
                continue
            for fd in fds:
                try:
                    if os.readlink(f"{base}/{fd}").startswith("/dev/dri/"):
                        files.setdefault(pid, []).append(f"/proc/{pid}/fdinfo/{fd}")
                except OSError:
                    pass
        self.files = files

    def sample(self, pids):
        """{pid: percent} for processes with GPU counters; None if no driver has them."""
        now = time.monotonic()
        if now - self.scanned >= self.RESCAN:
            self.scan(pids)
            self.scanned = now
        cur = {}
        for pid, paths in self.files.items():
            clients = {}
            for path in paths:
                text = read(path)
                if "drm-engine-" not in text:
                    continue
                cid, eng, cap = None, {}, {}
                for line in text.splitlines():
                    k, _, v = line.partition(":")
                    v = v.strip()
                    if k == "drm-client-id":
                        cid = v
                    elif k.startswith("drm-engine-capacity-"):
                        try:
                            cap[k[20:]] = max(1, int(v))
                        except ValueError:
                            pass
                    elif k.startswith("drm-engine-"):
                        try:
                            eng[k[11:]] = int(v.split()[0])
                        except (ValueError, IndexError):
                            pass
                if eng:
                    clients[cid or path] = {e: n / cap.get(e, 1) for e, n in eng.items()}
            if clients:
                total = {}
                for eng in clients.values():
                    for e, n in eng.items():
                        total[e] = total.get(e, 0) + n
                cur[pid] = total
        dt = (now - self.prev_t) if self.prev_t else None
        out = {}
        if dt:
            for pid, eng in cur.items():
                before = self.prev.get(pid)
                if before is None:
                    continue
                busy = max((max(0, n - before.get(e, n)) for e, n in eng.items()), default=0)
                out[pid] = round(min(100.0, busy / (dt * 1e9) * 100), 2)
        self.prev, self.prev_t = cur, now
        return out if cur else None


class Procs:
    def __init__(self):
        self.prev = {}
        self.prev_t = None
        self.users = {}
        self.gpu = GpuProcs()

    def sample(self, mem_total, gpu_total=None):
        now = time.monotonic()
        cur = {}
        rows = []
        threads = 0
        rss_total = 0
        try:
            pids = [p for p in os.listdir("/proc") if p.isdigit()]
        except OSError:
            pids = []
        dt = (now - self.prev_t) if self.prev_t else None
        for pid in pids:
            stat = read(f"/proc/{pid}/stat")
            if not stat:
                continue
            rp = stat.rfind(")")
            name = stat[stat.find("(") + 1: rp]
            f = stat[rp + 2:].split()
            try:
                ticks = int(f[11]) + int(f[12])
                nthreads = int(f[17])
                rss = int(f[21]) * PAGE
            except (IndexError, ValueError):
                continue
            threads += nthreads
            rss_total += rss
            cur[pid] = ticks
            if dt and pid in self.prev:
                # Share of the whole machine (every core), the same scale as
                # the CPU total, not of a single core as top shows it.
                cpu = (ticks - self.prev[pid]) / CLK_TCK / dt * 100 / NCPU
                rows.append((cpu, rss, pid, name, f[0]))
        self.prev, self.prev_t = cur, now
        rows.sort(key=lambda r: r[0], reverse=True)
        me = os.getuid()

        def mine(pid):
            try:
                return os.stat(f"/proc/{pid}").st_uid == me
            except OSError:
                return False

        # Each process's GPU share, where the driver counts it; null for
        # those it has no counters for (no GPU open, or a driver without).
        gpu = self.gpu.sample(pids) or {}
        # The driver's per-client engine time counts work queued on the GPU
        # as well as work running, and engines that overlap, so the shares
        # can add up past the GPU's own busy figure. Scaled down to it, they
        # are each process's part of what the GPU card shows.
        added = sum(gpu.values())
        if gpu_total is not None and added > gpu_total and added > 0:
            f = gpu_total / added
            gpu = {pid: round(v * f, 2) for pid, v in gpu.items()}

        def entry(r):
            return {"pid": int(r[2]), "name": clip(r[3], 32), "cpu": round(r[0], 2),
                    "mem": r[1], "memPct": round(r[1] / mem_total * 100, 2) if mem_total else 0,
                    "gpu": gpu.get(r[2]),
                    "state": r[4], "mine": mine(r[2])}
        top = [entry(r) for r in rows[:48]]
        # The biggest by memory too, for the processes card sorted by it.
        by_mem = sorted(rows, key=lambda r: r[1], reverse=True)[:48]
        top_mem = [entry(r) for r in by_mem]
        # The biggest GPU users, for the card sorted by GPU.
        by_gpu = sorted((r for r in rows if r[2] in gpu), key=lambda r: gpu[r[2]], reverse=True)[:48]
        top_gpu = [entry(r) for r in by_gpu]
        # Every process's resident memory added up, for the card's "the
        # rest" line (shared pages count in each process that maps them).
        return {"count": len(cur), "threads": threads, "rssTotal": rss_total, "top": top, "topMem": top_mem,
                "topGpu": top_gpu, "gpuCounted": bool(gpu)}


class AllProcs:
    """Every process, with what the window's table shows and needs to act
    on it: owner, whether it is this user's (only those may be signalled),
    threads, state and command line."""

    def __init__(self):
        self.prev = {}
        self.prev_t = None
        self.names = {}
        self.me = os.getuid()

    def user(self, uid):
        if uid not in self.names:
            try:
                import pwd
                self.names[uid] = pwd.getpwuid(uid).pw_name
            except (KeyError, ImportError):
                self.names[uid] = str(uid)
        return self.names[uid]

    def sample(self, mem_total):
        now = time.monotonic()
        dt = (now - self.prev_t) if self.prev_t else None
        cur, out = {}, []
        try:
            pids = [p for p in os.listdir("/proc") if p.isdigit()]
        except OSError:
            pids = []
        for pid in pids:
            stat = read(f"/proc/{pid}/stat")
            if not stat:
                continue
            rp = stat.rfind(")")
            name = stat[stat.find("(") + 1: rp]
            f = stat[rp + 2:].split()
            try:
                ticks = int(f[11]) + int(f[12])
                nthreads = int(f[17])
                rss = int(f[21]) * PAGE
                uid = os.stat(f"/proc/{pid}").st_uid
            except (IndexError, ValueError, OSError):
                continue
            cur[pid] = ticks
            cpu = 0.0
            if dt and pid in self.prev:
                cpu = max(0.0, (ticks - self.prev[pid]) / CLK_TCK / dt * 100 / NCPU)
            cmd = read(f"/proc/{pid}/cmdline").replace("\0", " ").strip()
            out.append({"pid": int(pid), "name": clip(name, 40), "user": clip(self.user(uid), 24),
                        "mine": uid == self.me, "cpu": round(cpu, 2), "mem": rss,
                        "memPct": round(rss / mem_total * 100, 2) if mem_total else 0,
                        "threads": nthreads, "state": f[0],
                        # Kernel threads have no command line.
                        "cmd": clip(cmd or f"[{name}]", 200)})
        self.prev, self.prev_t = cur, now
        return out


def procs_main():
    procs = AllProcs()
    procs.sample(1)
    time.sleep(min(INTERVAL, 0.5))
    while True:
        now = time.monotonic()
        mem_total = memory()["total"]
        rows = procs.sample(mem_total)
        line = {"t": time.time(), "procs": rows}
        try:
            sys.stdout.write(json.dumps(line, separators=(",", ":")) + "\n")
            sys.stdout.flush()
        except BrokenPipeError:
            return
        time.sleep(max(0.05, INTERVAL - (time.monotonic() - now)))


# ------------------------------------------------------------------ services

def systemctl_units(user, state):
    cmd = ["systemctl"] + (["--user"] if user else []) + [
        "list-units", "--type=service", f"--state={state}", "--no-legend", "--plain", "--no-pager"]
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=3)
    except (OSError, subprocess.SubprocessError):
        return None
    if res.returncode != 0:
        return None
    out = res.stdout
    units = []
    for line in out.splitlines():
        p = line.split(None, 4)
        if len(p) >= 4 and p[0].endswith(".service"):
            units.append({"name": clip(p[0][:-8], 48), "desc": clip(p[4] if len(p) > 4 else "", 64),
                          "user": user})
    return units


_last_units = {}


def units_or_last(user, state):
    """A systemctl call that times out or fails keeps the last good answer,
    rather than reporting that nothing is running."""
    units = systemctl_units(user, state)
    if units is None:
        return _last_units.get((user, state), [])
    _last_units[(user, state)] = units
    return units


def services():
    running = units_or_last(False, "running") + units_or_last(True, "running")
    failed = units_or_last(False, "failed") + units_or_last(True, "failed")
    running.sort(key=lambda u: u["name"].lower())
    return {
        "running": len(running),
        "system": sum(1 for u in running if not u["user"]),
        "user": sum(1 for u in running if u["user"]),
        "failed": len(failed),
        "failedList": failed[:12],
        "list": running[:80],
    }


# ---------------------------------------------------------------------- hwmon

# Default thresholds for chips that report none: below 80 °C is normal for
# almost anything in a desktop, including 10GBASE-T network chips that idle
# in the 60s.
TEMP_WARN = 80.0
TEMP_BAD = 95.0
DEVICE_ORDER = ["cpu", "gpu", "ssd", "smc", "ethernet", "wifi", "audio", "board", "other"]


def hwmon_device(chip, d):
    """What a hwmon chip is, as a kind the UI translates plus a short detail."""
    c = chip.lower()
    if os.path.isdir(f"/sys/class/net/{chip}"):
        speed = read_int(f"/sys/class/net/{chip}/speed")
        wireless = os.path.isdir(f"/sys/class/net/{chip}/wireless")
        detail = ""
        if speed and speed > 0:
            detail = f"{speed // 1000}G" if speed >= 1000 else f"{speed}M"
        return ("wifi" if wireless else "ethernet"), clip(" ".join(x for x in (detail, chip) if x), 24)
    if c == "nvme":
        return "ssd", "NVMe"
    if c.startswith(("iwlwifi", "ath", "mt7", "brcmfmac")):
        return "wifi", ""
    if c.startswith(("k10temp", "coretemp", "zenpower", "cpu_thermal", "cpu-thermal")):
        return "cpu", ""
    if c.startswith(("amdgpu", "radeon", "nouveau", "i915", "xe", "asahi", "aurora")):
        return "gpu", ""
    if c.startswith("macsmc"):
        return "smc", ""
    if c.startswith(("tas2", "cs42", "snd")):
        return "audio", clip(chip, 24)
    if c.startswith(("acpitz", "pch_", "soc_thermal")):
        return "board", ""
    return "other", clip(chip, 24)


def temp_part(label, chip):
    """The sensor's own name within its device, without the noise."""
    part = re.sub(r"\s*(temperature|temp)\s*$", "", label, flags=re.I).strip()
    if not part or part.lower() == chip.lower() or part.lower() == "composite":
        return ""
    return clip(part, 28)


def sensors():
    fans, temps = [], []
    power = None
    base = "/sys/class/hwmon"
    try:
        mons = sorted(os.listdir(base))
    except OSError:
        mons = []
    for h in mons:
        d = f"{base}/{h}"
        chip = read(f"{d}/name").strip()
        try:
            files = os.listdir(d)
        except OSError:
            continue
        device = None
        for fn in sorted(files):
            m = re.fullmatch(r"(fan|temp|power)(\d+)_input", fn)
            if not m:
                continue
            kind, n = m.group(1), m.group(2)
            label = read(f"{d}/{kind}{n}_label").strip() or chip
            val = read_int(f"{d}/{fn}")
            if val is None:
                continue
            if kind == "fan":
                fans.append({"label": clip(label, 32), "rpm": val,
                             "max": read_int(f"{d}/fan{n}_max")})
            elif kind == "temp":
                if not -40000 < val < 150000:
                    continue
                if device is None:
                    device = hwmon_device(chip, d)
                # Use the chip's own limits when it publishes them.
                crit = read_int(f"{d}/temp{n}_crit")
                high = read_int(f"{d}/temp{n}_max")
                bad = crit / 1000 if crit and 30000 < crit < 150000 else TEMP_BAD
                warn = high / 1000 if high and 30000 < high < bad * 1000 else min(TEMP_WARN, bad - 10)
                temps.append({"key": f"{h}/{n}", "kind": device[0], "device": device[1],
                              "part": temp_part(label, chip),
                              "chip": clip(chip, 32), "c": val / 1000, "warn": warn, "bad": bad})
            elif kind == "power" and power is None and "total" in label.lower():
                power = val / 1e6
    # Hottest first; ties keep a stable device order.
    temps.sort(key=lambda t: (-round(t["c"]), DEVICE_ORDER.index(t["kind"]), t["device"], t["part"]))
    return {"fans": fans[:6], "temps": temps[:12], "powerW": power}


# ------------------------------------------------------------------------ main

def main():
    static = static_info()
    gpu = Gpu()
    procs = Procs()
    pdisks = physical_disks()
    pinger = None
    if PING_HOST and shutil.which("ping"):
        pinger = Pinger(PING_HOST)
        pinger.start()

    prev_cpu = cpu_times()
    clusters = cpu_clusters()
    core_kinds = [""] * (os.cpu_count() or 0)
    for kind, ids in clusters:
        for i in ids:
            if i < len(core_kinds):
                core_kinds[i] = kind
    if not clusters:
        core_kinds = []
    netclock = NetClock()
    netclock.start()
    prev_net = netclock.snapshot()
    net_rates = {}
    prev_io = disk_io(pdisks)
    prev_t = time.monotonic()
    gpu.sample()
    procs.sample(0)

    slow = {"services": services(), "ifaces": iface_info(), "gateway": gateway(), "disks": disks()}
    slow_at = time.monotonic()
    slow_every = max(5.0, INTERVAL * 2)

    time.sleep(min(INTERVAL, 0.5))
    while True:
        now = time.monotonic()
        dt = max(1e-3, now - prev_t)

        cur_cpu = cpu_times()
        per = []
        for (t1, i1, _), (t0, i0, _) in zip(cur_cpu, prev_cpu):
            dtot = t1 - t0
            per.append(0.0 if dtot <= 0 else max(0.0, min(100.0, (1 - (i1 - i0) / dtot) * 100)))
        split = cpu_split(cur_cpu, prev_cpu)
        prev_cpu = cur_cpu
        freqs, fmax = cpu_freqs()
        cores = per[1:]
        groups = []
        for kind, ids in clusters:
            u = [cores[i] for i in ids if i < len(cores)]
            f = [freqs[i] for i in ids if i < len(freqs) and freqs[i]]
            groups.append({"kind": kind, "count": len(ids),
                           "util": round(sum(u) / len(u), 2) if u else 0,
                           "freqMhz": round(sum(f) / len(f)) if f else 0})
        load = read("/proc/loadavg").split()

        cur_net = netclock.snapshot()
        ifaces = []
        for name, (rx, tx, mrx, mtx) in cur_net.items():
            p = prev_net.get(name, [rx, tx, mrx, mtx])
            last = net_rates.get(name, (0.0, 0.0))
            rate = (counter_rate(rx, mrx, p[0], p[2], last[0], dt, now),
                    counter_rate(tx, mtx, p[1], p[3], last[1], dt, now))
            net_rates[name] = rate
            meta = slow["ifaces"].get(name, {})
            ifaces.append({"name": clip(name, 24), "rx": rate[0], "tx": rate[1],
                           "rxTotal": rx, "txTotal": tx, **meta})
        prev_net = cur_net
        primary = default_iface()
        prim = next((i for i in ifaces if i["name"] == primary), None)

        cur_io = disk_io(pdisks)
        io = {"read": max(0, cur_io[0] - prev_io[0]) / dt, "write": max(0, cur_io[1] - prev_io[1]) / dt}
        prev_io = cur_io
        prev_t = now

        mem = memory()
        if now - slow_at >= slow_every:
            slow = {"services": services(), "ifaces": iface_info(), "gateway": gateway(), "disks": disks()}
            slow_at = now

        uptime = float(read("/proc/uptime", "0").split()[0] or 0)
        gpu_now = gpu.sample()
        sample = {
            "t": time.time(),
            "interval": INTERVAL,
            **static,
            "uptime": uptime,
            "cpu": {
                "total": per[0] if per else 0,
                "cores": per[1:],
                "freqMhz": sum(x for x in freqs if x) / max(1, sum(1 for x in freqs if x)),
                "clusters": groups,
                # "P" or "E" for each core, in core order; empty on uniform CPUs.
                "coreKinds": core_kinds,
                "split": split,
                "freqMaxMhz": fmax,
                "freqs": freqs,
                "load": [float(x) for x in load[:3]] if len(load) >= 3 else [0, 0, 0],
            },
            "gpu": gpu_now,
            "mem": mem,
            "disks": slow["disks"],
            "io": io,
            "net": {
                "primary": primary,
                "gateway": slow["gateway"],
                "rx": prim["rx"] if prim else sum(i["rx"] for i in ifaces),
                "tx": prim["tx"] if prim else sum(i["tx"] for i in ifaces),
                "ifaces": sorted(ifaces, key=lambda i: (i["name"] != primary, not i.get("up"), i["name"]))[:6],
                "ping": {"host": PING_HOST, "ms": pinger.ms if pinger else None,
                         "ok": pinger.ok if pinger else None},
            },
            "sensors": sensors(),
            "procs": procs.sample(mem["total"], gpu_now.get("util") if gpu_now else None),
            "services": slow["services"],
        }
        try:
            sys.stdout.write(json.dumps(sample, separators=(",", ":")) + "\n")
            sys.stdout.flush()
        except BrokenPipeError:
            return
        spent = time.monotonic() - now
        time.sleep(max(0.05, INTERVAL - spent))


if __name__ == "__main__":
    try:
        procs_main() if MODE == "procs" else main()
    except KeyboardInterrupt:
        pass
