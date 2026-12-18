#!/usr/bin/env python3
"""Top apps by memory and by CPU, plus per-thread load, for the bar's monitor pop-up.

Prints one JSON line straight away (memory only) and then one every 2 s while it runs; the pop-up
starts it when the "stay" pill appears and stops it when the pop-up closes.

  {"mem": [[name, MB, processes], ...10], "cpu": [[name, percent], ...10],
   "cores": [percent per thread], "ghz": average clock}

Processes are grouped by app name. Memory is PSS where it can be read (our own processes: shared
pages split fairly, so a browser's many processes don't count the same memory again and again),
RSS otherwise. CPU is percent of one thread, like top (200 = two threads busy).
"""
import json
import os
import sys
import time

CLK = os.sysconf("SC_CLK_TCK")
PAGE_KB = os.sysconf("SC_PAGE_SIZE") // 1024
NAMES = {
    "claude": "Claude Code", "qs": "Quickshell (bar)", "quickshell": "Quickshell (bar)",
    "brave": "Brave", "chrome": "Chrome", "firefox": "Firefox", "code": "VS Code",
    "clangd.main": "clangd", "node-MainThread": "Node", "node": "Node", "foot": "foot",
    "systemd-journal": "systemd-journald", "xdg-desktop-por": "Desktop portal",
    "pipewire": "PipeWire", "pipewire-pulse": "PipeWire", "wireplumber": "PipeWire",
    "NetworkManager": "NetworkManager", "Xwayland": "Xwayland", "dolphin": "Dolphin",
    "telegram-deskto": "Telegram", "Discord": "Discord", "spotify": "Spotify", "kodi.bin": "Kodi",
}


def app_name(comm):
    if comm.startswith(("kworker", "ksoftirqd", "rcu_", "migration", "irq/", "kthreadd")):
        return "Kernel workers"
    if comm in NAMES:
        return NAMES[comm]
    base = comm.split("/")[0].split(":")[0]
    return NAMES.get(base, base)


def processes():
    """pid -> (app, cpu ticks, memory kB)"""
    out = {}
    me = str(os.getpid())
    for pid in os.listdir("/proc"):
        if not pid.isdigit() or pid == me:  # not this script itself
            continue
        try:
            with open(f"/proc/{pid}/stat") as f:
                stat = f.read()
            comm = stat[stat.index("(") + 1:stat.rindex(")")]
            rest = stat[stat.rindex(")") + 2:].split()
            ticks = int(rest[11]) + int(rest[12])  # utime + stime
            kb = int(rest[21]) * PAGE_KB            # rss
            try:
                with open(f"/proc/{pid}/smaps_rollup") as f:
                    for line in f:
                        if line.startswith("Pss:"):
                            kb = int(line.split()[1])
                            break
            except OSError:
                pass  # not ours: keep RSS
            out[pid] = (app_name(comm), ticks, kb)
        except (OSError, ValueError, IndexError):
            continue  # gone, or a kernel thread with no stat to speak of
    return out


def cpu_times():
    rows = []
    with open("/proc/stat") as f:
        for line in f:
            if line.startswith("cpu") and line[3].isdigit():
                v = [int(x) for x in line.split()[1:]]
                rows.append((sum(v), v[3] + v[4]))  # total, idle + iowait
    return rows


def clock_ghz():
    vals = []
    for c in range(os.cpu_count() or 1):
        try:
            with open(f"/sys/devices/system/cpu/cpu{c}/cpufreq/scaling_cur_freq") as f:
                vals.append(int(f.read()))
        except OSError:
            pass
    return round(sum(vals) / len(vals) / 1e6, 1) if vals else 0


def top_memory(procs):
    apps = {}
    for app, _, kb in procs.values():
        mb, n = apps.get(app, (0, 0))
        apps[app] = (mb + kb / 1024, n + 1)
    best = sorted(apps.items(), key=lambda kv: kv[1][0], reverse=True)[:10]
    return [[a, round(mb), n] for a, (mb, n) in best]


def emit(obj):
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


def main():
    prev = processes()
    prev_cpu = cpu_times()
    prev_t = time.monotonic()
    emit({"mem": top_memory(prev), "cpu": [], "cores": [], "ghz": clock_ghz()})
    while True:
        time.sleep(2)
        now = processes()
        now_cpu = cpu_times()
        t = time.monotonic()
        dt = max(t - prev_t, 0.001)
        apps = {}
        for pid, (app, ticks, _) in now.items():
            if pid in prev:
                d = ticks - prev[pid][1]
                if d > 0:
                    apps[app] = apps.get(app, 0) + d / CLK / dt * 100
        cpu = sorted(apps.items(), key=lambda kv: kv[1], reverse=True)[:10]
        cores = []
        for (t1, i1), (t2, i2) in zip(prev_cpu, now_cpu):
            dtot = t2 - t1
            cores.append(round(100 * (1 - (i2 - i1) / dtot)) if dtot > 0 else 0)
        emit({"mem": top_memory(now), "cpu": [[a, round(p, 1)] for a, p in cpu],
              "cores": cores, "ghz": clock_ghz()})
        prev, prev_cpu, prev_t = now, now_cpu, t


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        os._exit(0)  # the pop-up closed: leave quietly, no flush error
