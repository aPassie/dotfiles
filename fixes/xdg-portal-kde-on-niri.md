# KDE file picker on niri: routing xdg-desktop-portal per interface, and why it looks unthemed

Applies to: niri with `xdg-desktop-portal`, `xdg-desktop-portal-kde` and `xdg-desktop-portal-gnome` installed.

## What you see

- Browsers and apps show a GTK file picker or "Open With" dialog that does not match a Qt/Dolphin desktop, and you want the KDE one.
- You switch the picker to the KDE backend and it renders as plain default Qt, ignoring your theme.
- Or, worse: you route everything to KDE and screen sharing and recording stop working.

## Why

File choosers, app choosers and permission dialogs come from xdg-desktop-portal, which picks a backend per interface. On niri you choose that in `~/.config/xdg-desktop-portal/niri-portals.conf`.

Two things bite:

1. **Theming.** The portal runs as a dbus-activated systemd user service, so it does not inherit the Qt theme variables niri sets for apps it launches. Without them the KDE picker is unthemed.
2. **ScreenCast and Screenshot.** The KDE implementations assume KWin and break on niri. Routing those interfaces to KDE kills screen sharing and screen capture.

## Fix

Route only the dialogs to KDE and keep the capture interfaces on GNOME:

```ini
# ~/.config/xdg-desktop-portal/niri-portals.conf
[preferred]
default = gnome;gtk
org.freedesktop.impl.portal.ScreenCast = gnome
org.freedesktop.impl.portal.Screenshot = gnome
org.freedesktop.impl.portal.Access = kde
org.freedesktop.impl.portal.AppChooser = kde
org.freedesktop.impl.portal.FileChooser = kde
org.freedesktop.impl.portal.Notification = gtk
```

Mirror the Qt theme variables into the systemd/dbus user environment, which dbus-activated services do read:

```sh
# ~/.config/environment.d/50-qt-theme.conf
QT_QPA_PLATFORMTHEME=kde
QT_STYLE_OVERRIDE=Darkly
```

Use whatever Qt style you actually run in place of `Darkly`. `environment.d` is read at login, so log out and back in.

Apply routing changes without logging out:

```sh
systemctl --user restart xdg-desktop-portal.service
```

The KDE backend is dbus-activated fresh. Browsers cache their portal connection per process, so fully quit the browser (Chrome in my case) before expecting it to pick up the change.

To go back for a given dialog, set that interface to `gtk` or `gnome`.

## In this repo

- [`../.config/xdg-desktop-portal/niri-portals.conf`](../.config/xdg-desktop-portal/niri-portals.conf)
- [`../.config/environment.d/50-qt-theme.conf`](../.config/environment.d/50-qt-theme.conf)
