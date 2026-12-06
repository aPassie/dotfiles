# Quickshell screenshot / screen-record crashes on Qt 6.11 (regionSelector segfault)

Applies to: Quickshell with the illogical-impulse ("ii") config, Qt 6.11.0, niri.

## What you see

Triggering a screenshot or a screen recording from the shell crashes. In my config both actions go through `qs -c ii ipc call region screenshot|record`, so both die the same way.

## Why

The Quickshell `regionSelector` overlay segfaults on Qt 6.11.0. The crash is a null dereference of a `QScreen` in `QWaylandWindow::calculateScreenFromSurfaceEvents`. Both the screenshot and record actions use that module, so both crash.

I switched away from it. The plan is to go back to the Quickshell selectors only once `qt6-wayland` newer than 6.11.0 ships a fix. I have not checked whether that has happened yet.

## Fix

### Screenshots: use niri's own actions

niri has native screenshot actions, so no overlay from the shell is needed. In `config.d/70-binds.kdl`:

```kdl
Mod+Shift+S        hotkey-overlay-title="Screenshot region"          { screenshot; }
Mod+Alt+Shift+S    hotkey-overlay-title="Screenshot focused window"  { screenshot-window; }
Print      { screenshot; }
Ctrl+Print { screenshot-screen; }
Alt+Print  { screenshot-window; }
```

Screenshots go to `~/Pictures/Screenshots` and the clipboard.

Spectacle is not an alternative here: its Wayland backend is KWin-only, so it does not run on niri.

niri's screenshot UI always uses the `crosshair` cursor and has no option to change that. I made a user cursor theme that inherits Bibata and symlinks `crosshair` and `cross` to `left_ptr`, and set it in niri's `cursor` block (`xcursor-theme "Bibata-Modern-Classic-NoCross"`). Setting the theme back undoes it.

### Recording: a wf-recorder wrapper

`niri-record` is a small toggle script around `wf-recorder` with hardware H.264 encoding through VAAPI:

```sh
CODEC=(--codec h264_vaapi --device /dev/dri/renderD128)
```

```sh
niri-record screen          # record the focused output (video only)
niri-record region          # drag-select a region with slurp
niri-record screen sound    # also capture the default sink monitor
```

Running it again while a recording is active stops and finalizes the file in `~/Videos/Recordings`. If a recording comes out broken or empty, delete the `CODEC=(...)` line and `wf-recorder` falls back to software x264. Bound to `Mod+Alt+R` (screen) and `Mod+Alt+Shift+R` (region).

`niri-record` needs `wf-recorder` and `slurp` (region mode only).

## In this repo

- [`../.local/bin/niri-record`](../.local/bin/niri-record)
- [`../.config/niri/config.d/70-binds.kdl`](../.config/niri/config.d/70-binds.kdl): screenshot and record binds
- [`../.config/niri/config.d/10-input-and-cursor.kdl`](../.config/niri/config.d/10-input-and-cursor.kdl): the cursor theme setting
