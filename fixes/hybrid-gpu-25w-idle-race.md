# Laptop randomly idles at ~25 W instead of ~9 W (AMD iGPU + NVIDIA dGPU, dGPU powered off by script)

Applies to: Lenovo Legion Slim 5 16APH8 (Ryzen 7 7840HS, Radeon 780M, RTX 4060 Mobile) on CachyOS, kernel 7.0.x, with the dGPU's driver blacklisted and its power rail cut at boot via `acpi_call`. The ACPI paths in the script are specific to this board.

## What you see

- Idle battery draw is about 25 W on some boots and about 9 W on others. Rebooting "fixes" it, at random.
- The iGPU and CPU look idle: `amdgpu_pm_info` showed the SoC at about 5 W while the battery was drawing about 25 W. The extra power is going somewhere else.

## Why

I cut the dGPU's power rail at boot from a systemd service (`disable-nvidia-dgpu.service`), which runs a script that uses `acpi_call` to:

1. evaluate the Optimus `_DSM` (function 0x1A, setting OPCE=3), then
2. call `PEGP._PS3`, which takes the OPCE==3 branch into `PG00._OFF`.

The old version of the script ran the PCI bridge `remove` in the background and immediately ran the power-off. So `_PS3` raced the bridge teardown. On boots where it lost the race, the rail stayed energized, costing about 15 W extra. That race is the randomness.

Bisection that confirmed it: calling `PG00._OFF` alone drops only about 4 W. The full `_DSM` plus `_PS3` sequence reaches about 9 W.

## Fix

Two changes in the script:

- Wait (capped at 8 s) for the bridge to actually leave the PCI tree before the ACPI power-off.
- Read `PG00._STA` after the power-off; if the rail is not off (`_STA` not 0), repeat the `_DSM` plus `_PS3` sequence, up to 5 attempts.

```sh
for _ in $(seq 1 40); do
    [ -e "/sys/bus/pci/devices/${BRIDGE}" ] || break
    sleep 0.2
done

railoff=0
for attempt in 1 2 3 4 5; do
    rc_dsm=$(acpi "$DSM_SET_OPCE3")
    rc_ps3=$(acpi "$PEGP_PS3")
    sleep 1
    sta=$(acpi "$PG00_STA")
    if [ "$sta" = "0x0" ] || [ "$sta" = "0" ]; then railoff=1; break; fi
    sleep 1
done
```

The script logs the outcome with `logger`, so you can check each boot:

```sh
journalctl -t disable-nvidia-dgpu -b
```

After the fix, idle measured about 9.9 W, with the log showing `attempt=1 railoff=1`.

Order matters: the PCI remove must happen while the link is still up. Running `_PS3` first puts the link in L2/L3 and later writes to `/sys/.../remove` hang forever in D-state.

Un-blacklisting nouveau would probably also work, since the driver would put the dGPU into D3cold itself. I wanted no dGPU driver at all, so I kept the script.

### Two related bugs in the same script

- **Resume.** A system-sleep hook runs the script on every resume, and it hot-removed the dGPU unconditionally. If the dGPU was driving an HDMI output across the suspend, niri still held its DRM card, the removal deadlocked in D-state, and both screens stayed black until reboot. I added a `dgpu_in_use` guard that skips the removal when the display service is active or the nvidia modules are really in use.
- **Boot hang.** On one kernel, booting on the charger hung before the login screen. The nvidia driver was auto-loading and the removal ran inside the driver, deadlocking against a power-profile ACPI event. `nvidia-no-autoload.conf` blacklists the nvidia modules so nothing binds at boot. When I wrote this up I had verified it on a battery boot, not yet on a charger boot.

## In this repo

- [`../system/usr/local/sbin/disable-nvidia-dgpu.sh`](../system/usr/local/sbin/disable-nvidia-dgpu.sh)
- [`../system/etc/systemd/system/disable-nvidia-dgpu.service`](../system/etc/systemd/system/disable-nvidia-dgpu.service)
- [`../system/etc/modprobe.d/blacklist-nvidia-dgpu.conf`](../system/etc/modprobe.d/blacklist-nvidia-dgpu.conf)
- [`../system/etc/modprobe.d/nvidia-no-autoload.conf`](../system/etc/modprobe.d/nvidia-no-autoload.conf)
