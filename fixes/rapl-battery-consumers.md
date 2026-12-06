# Per-app power draw in watts on Linux (RAPL package power split by CPU share)

Applies to: CPUs that expose RAPL under `/sys/class/powercap/intel-rapl:0` (my laptop is an AMD Ryzen 7 7840HS and exposes it there).

## What you see

You want "which app is draining my battery" in real watts. Linux has no per-process power API, so tools usually show CPU percentage, which is not watts.

## Why

There is no way to measure per-process power directly. The method used by scaphandre and powerjoular is an estimate, and so is mine:

1. Read the RAPL package energy counter (`energy_uj`, which covers CPU, iGPU and uncore) over a 1 second window to get total package watts.
2. Split those watts across processes by each process's share of total CPU time in the same window (`/proc/[pid]/stat` utime + stime against the total from `/proc/stat`).

Kernel threads are skipped using the `PF_KTHREAD` flag (0x00200000, field 9 of `stat`). Processes are grouped by name. A discrete GPU is not included. On my machine it is powered off, and the active iGPU is already inside the package number.

Numbers are near zero at idle, which is honest, and climb to whole watts under load. If you want bigger idle numbers with the same ranking, divide by busy jiffies instead of total jiffies.

The second problem is permissions: `energy_uj` is root-only by default (a mitigation for the PLATYPUS power side-channel, CVE-2020-8694).

## Fix

Make the powercap tree world-readable with a udev rule, so the reader needs no sudo at runtime:

```
# /etc/udev/rules.d/99-rapl-readable.rules
SUBSYSTEM=="powercap", ACTION=="add", RUN+="/bin/chmod -R a+r /sys/devices/virtual/powercap"
```

```sh
sudo udevadm control --reload
sudo udevadm trigger --subsystem-match=powercap --action=add
```

Trade-off: this reopens the local RAPL power side-channel that the root-only default closes. I accepted that on a single-user laptop. The alternative is a NOPASSWD sudo helper.

`ii-battery-power` is a Python script that does the 1 second sample and prints JSON: `{"package": <watts>, "top": [{"name": ..., "watts": ...}]}` with the top 5. If RAPL is not readable it prints an `rapl-unreadable` error object instead of failing. Run it by hand:

```sh
ii-battery-power
```

In my shell, clicking the battery pill pins the battery popup open and shows that list, refreshing about every 2 seconds, and the script only runs while the popup is expanded.

## In this repo

- [`../.local/bin/ii-battery-power`](../.local/bin/ii-battery-power)
- [`../system/etc/udev/rules.d/99-rapl-readable.rules`](../system/etc/udev/rules.d/99-rapl-readable.rules)
- [`../.config/quickshell/ii/modules/ii/glassbar/GlassBatteryPopup.qml`](../.config/quickshell/ii/modules/ii/glassbar/GlassBatteryPopup.qml): the popup that calls the script
