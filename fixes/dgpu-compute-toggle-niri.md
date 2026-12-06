# Turning an NVIDIA dGPU on for CUDA or HDMI on niri without hangs (nvidia_drm, DRM card, teardown stuck)

Applies to: Lenovo Legion Slim 5 (RTX 4060 Mobile), `nvidia-open-dkms`, niri, with the dGPU powered off by default (see [hybrid-gpu-25w-idle-race.md](hybrid-gpu-25w-idle-race.md)).

## What you see

I wanted the dGPU off by default (about 10 W idle) but available on demand for CUDA or for the HDMI port, which is wired to the dGPU. Naive versions of this fail in three ways:

- Starting a compute-only mode makes niri grab the NVIDIA card, and the modules can no longer be unloaded.
- Stopping the service while niri is running hangs for about 8 minutes in D-state and survives `SIGKILL`.
- After a refused teardown the unit shows inactive while the GPU is still up.

## Why

- The open `nvidia.ko` pulls in `nvidia_modeset` and `nvidia_drm` (modeset=1) automatically. `nvidia_drm` registers a DRM card, and niri opens it live. That pins the module and the teardown fails.
- A PCI hot-remove of the dGPU blocks in D-state if a running compositor still holds its DRM node. In my journal: "Stopping timed out", `SIGKILL` twice, "Processes still around", about 7m48s wall. niri keeps the card open as a secondary render GPU until it exits, so a full in-session power-off is not achievable.
- The NVIDIA resource manager lingers for about 2 s after the last user, so an immediate `modprobe -r` can fail.

## Fix

**Two modes, two systemd units**, neither enabled at boot, each stopping the other first:

```ini
# dgpu-compute.service
ExecStartPre=/usr/local/sbin/dgpu-guard-not-display
ExecStart=/usr/local/sbin/dgpu-enable-compute.sh
ExecStop=/usr/local/sbin/dgpu-disable.sh

# dgpu-display.service
ExecStartPre=-/usr/bin/systemctl stop dgpu-compute.service
ExecStart=/usr/local/sbin/dgpu-enable-display.sh
ExecStop=/usr/local/sbin/dgpu-disable.sh
```

**Block `nvidia_drm` and `nvidia_modeset` in compute mode** so niri has nothing to grab. CUDA only needs `nvidia` and `nvidia_uvm`:

```
install nvidia-modeset /bin/true
install nvidia-drm /bin/true
```

Display mode loads them explicitly with `modprobe --ignore-install ... modeset=1`.

**Display mode is a superset of compute** (it also loads nvidia and uvm), so CUDA works while the monitor is on. `dgpu-guard-not-display` refuses to start compute mode while `nvidia_drm` is loaded, because a display-to-compute switch would mean hot-removing a card niri holds.

**Never hot-remove while the card is held.** `dgpu-disable.sh` checks `fuser` on the dGPU's DRM nodes and refuses the display-mode removal if anything holds them, so it cannot hang. It also refuses while a real CUDA job holds `/dev/nvidia-uvm`, and retries `modprobe -r` for about 15 s to ride out the resource manager draining.

**Defer teardown to logout.** A user unit ordered before niri stops after niri exits, when the card is free:

```ini
# ~/.config/systemd/user/dgpu-power-off.service
PartOf=graphical-session.target
Before=niri.service
ExecStop=/usr/bin/systemctl stop dgpu-display.service
```

**Blank, don't stop, mid-session.** Turning the external output off (`niri msg output HDMI-A-1 off`) lets the driver's fine-grained Runtime D3 suspend the dGPU. On this machine that reached D3cold within about 9 s.

I later found that with the stock driver setting this stopped working after a driver update (the `power` file under `/proc/driver/nvidia/gpus/` reported Runtime D3 as disabled by default). Check it with:

```sh
cat /proc/driver/nvidia/gpus/*/power
```

I staged `NVreg_DynamicPowerManagement=0x02` in a modprobe.d file as the fix. It only applies on the next nvidia load. I had not confirmed the result when I wrote this.

Check the current state any time with `dgpu-status`, which prints `off`, `compute`, `display` or `present`.

## In this repo

- [`../system/etc/systemd/system/dgpu-compute.service`](../system/etc/systemd/system/dgpu-compute.service)
- [`../system/etc/systemd/system/dgpu-display.service`](../system/etc/systemd/system/dgpu-display.service)
- [`../system/usr/local/sbin/dgpu-enable-compute.sh`](../system/usr/local/sbin/dgpu-enable-compute.sh), [`dgpu-enable-display.sh`](../system/usr/local/sbin/dgpu-enable-display.sh), [`dgpu-disable.sh`](../system/usr/local/sbin/dgpu-disable.sh), [`dgpu-guard-not-display`](../system/usr/local/sbin/dgpu-guard-not-display), [`dgpu-status`](../system/usr/local/sbin/dgpu-status)
- [`../system/etc/modprobe.d/nvidia-dgpu-compute.conf`](../system/etc/modprobe.d/nvidia-dgpu-compute.conf)
- [`../.config/systemd/user/dgpu-power-off.service`](../.config/systemd/user/dgpu-power-off.service)
- [`../.local/bin/niri-display-mode`](../.local/bin/niri-display-mode): starts the display service and waits for the output to appear
