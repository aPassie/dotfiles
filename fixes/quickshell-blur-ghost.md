# Frosted blur patch left behind after closing a Quickshell panel on niri

Applies to: Quickshell layer-shell panels using `BackgroundEffect.blurRegion`, niri 26.04 with background blur set to `xray false`.

## What you see

A panel closes (drop-down, launcher, OSD, notification) and a frosted rectangle stays where it was. Sometimes it is gone in a fraction of a second; sometimes it stays for seconds.

## Why

These are two different causes that look the same. Only the first was my bug.

**1. The blur region outlived the fade (my bug).** Each glass panel asks niri to blur behind it with `BackgroundEffect.blurRegion`. Until I fixed it, every fading surface kept its region until the window was destroyed after the fade animation. For about 200 ms after every close, niri blurred an empty patch.

**2. niri itself (not mine).** I also saw a ghost that stayed for seconds. A screenshot taken by niri showed it, and niri re-renders for screenshots, so niri was drawing it. Meanwhile 12 open/close cycles showed the Quickshell window always gone within a second. My blur mode is `xray false`, which niri documents as experimental in 26.04. I could not reproduce it on demand.

## Fix

**For cause 1:** gate each region on the open state, not on the window's lifetime. A region whose `item` is `null` is empty. Examples from my panels:

```qml
// launcher: pane region only while the pane is visible
Region { item: pane.visible ? pane : null; radius: 26 }

// OSD: the note only while it is shown
Region { item: note.visible ? note : null; radius: 14 }

// Quick Look: the whole frame follows the open flag
BackgroundEffect.blurRegion: Region { item: root.open ? frame : null; radius: 22 }
```

Any new glass surface should do the same. Popups that close instantly never had the problem.

**To tell the two apart:** while the ghost is visible, ask niri which layer surfaces exist:

```sh
niri msg layers | grep glass
```

(`glass` is the namespace prefix my panels use; use yours.) If a layer is listed, your surface is still alive and the region is yours to gate. If no layer is listed, niri is drawing blur for nothing: report it upstream, or set `xray true` for that layer rule, which blurs only the wallpaper and avoids the experimental path.

The rule that enables non-xray blur for my panels:

```kdl
layer-rule {
    match namespace="^quickshell:(mediaControls|glass|popup)$"
    background-effect {
        xray false
    }
}
```

## In this repo

- [`../.config/quickshell/ii/modules/ii/glassbar/`](../.config/quickshell/ii/modules/ii/glassbar/): the glass panels (see `GlassLauncherPanel.qml`, `GlassOsd.qml`, `GlassQuickLook.qml` for the gating)
- [`../.config/niri/config.d/30-window-rules.kdl`](../.config/niri/config.d/30-window-rules.kdl): the `xray false` layer rule
