# Screen goes black about a minute after unlocking (hypridle + hyprlock on niri)

Applies to: hyprlock, hypridle (hyprlock 0.9.6 was the version I checked other behaviour on), niri.

## What you see

You lock the laptop, unlock it, and within about a minute the screen blanks while you are using it. Any input wakes it again.

## Why

hyprlock releases its own `ext-session-lock` and exits, but never tells logind that the session is unlocked. So logind never emits an Unlock signal, and hypridle's `unlock_cmd` never runs.

In my config `unlock_cmd` is what stops the screen-off timer. The timer is started by `lock_cmd`, and also by `after_sleep_cmd` after a resume from suspend. With `unlock_cmd` never firing, the 60 second timer stays armed and later runs `niri msg action power-off-monitors` while you are active.

The screen wakes on input because niri's `power-off-monitors` restores itself on input. That part is normal.

To confirm on your machine:

```sh
journalctl --user -u hypridle.service
journalctl --user -u screenoff-after-lock.service
```

Look in the hypridle log for a "Got Lock" with no matching "Got Unlock".

## Fix

Make the screen-off service check that hyprlock is still running before it blanks anything. If you already unlocked, a stale timer becomes a no-op:

```ini
# ~/.config/systemd/user/screenoff-after-lock.service
[Service]
Type=oneshot
ExecStart=/usr/bin/bash -c '/usr/bin/pidof hyprlock >/dev/null 2>&1 && /usr/bin/niri msg action power-off-monitors || true'
```

Then:

```sh
systemctl --user daemon-reload
```

There is no trade-off: the screen still blanks 60 seconds after locking while locked, and never after unlocking.

For reference, the pieces in `hypridle.conf` and the timer:

```
$start_screenoff = systemctl --user restart screenoff-after-lock.timer
$cancel_screenoff = systemctl --user stop screenoff-after-lock.timer

general {
    lock_cmd = ($lock_cmd) & $start_screenoff
    unlock_cmd = $cancel_screenoff; niri msg action power-on-monitors
    after_sleep_cmd = $start_screenoff
}
```

```ini
# screenoff-after-lock.timer
[Timer]
OnActiveSec=60s
```

A deeper fix would be running `loginctl unlock-session` after hyprlock exits in `lock_cmd`, so `unlock_cmd` fires properly. I did not apply it; the guard above was enough for the symptom.

## In this repo

- [`../.config/systemd/user/screenoff-after-lock.service`](../.config/systemd/user/screenoff-after-lock.service)
- [`../.config/systemd/user/screenoff-after-lock.timer`](../.config/systemd/user/screenoff-after-lock.timer)
- [`../.config/hypr/hypridle.conf`](../.config/hypr/hypridle.conf)
