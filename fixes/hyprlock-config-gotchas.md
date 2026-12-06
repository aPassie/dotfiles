# hyprlock config gotchas: font size, label position, shapes, letter-spacing, `#` in colours

Applies to: hyprlock 0.9.6 (everything below was checked against that version).

## What you see

When you design a custom lock screen, several things behave differently from what you would guess:

- Text is bigger or smaller than the pixel size you intended.
- A label lands somewhere other than the coordinates you gave.
- A `shape` you added covers your labels.
- You want letter-spacing and there is no property for it.
- A hex colour inside a markup string silently breaks the whole string.

## Why and fix

**`font_size` is Pango points at 96 dpi.** Pixels = `font_size` x 4/3. To mock a label outside hyprlock use the same engine: `pango-view --font="<family> <font_size>" --margin=0`. ImageMagick's `-pointsize` at default density is pixels, so use `font_size / 0.75` there.

**`position` is the top-left of the Pango logical box, not of the visible ink.** To land the ink on a target pixel, subtract the ink offset (measure it with ImageMagick's `-trim -format "%X%Y"`).

**With `valign = top`, y is negative going down.** `position = 56, -44` puts the label 44 px from the top.

**Widgets render in config order.** Declare a `shape` before the labels that sit on it, or it draws over them. `shape` works (supports size, color, rounding, border_size, border_color) but is not listed in `--help`; I confirmed it from the binary's strings. There is no blur or shadow on it; fake a drop shadow with a second, offset shape declared first.

**There is no letter-spacing property, but Pango markup works.** The unit is 1/1024 px, so 4500 is about 4.4 px:

```
text = <span letter_spacing='5000'>SOME TEXT</span>
```

`text = cmd[...]` runs through a shell, so `$(...)`, pipes and `tr` all work.

**`#` starts a comment, even inside a value.** This is silently truncated at the `#`:

```
fail_text = <span color='#A63F35'>wrong</span>
```

It renders as broken literal markup. Use a Pango named colour instead, with no `#` anywhere in the value: `brown`, `firebrick`, `sienna`.

**Verify unknown keys before relying on them.** For example `fail_transition` is not a property in 0.9.6. Check against `strings $(which hyprlock)`.

**To see a state you cannot easily trigger** (like `fail_text`), paste the same markup into `placeholder_text` in a scratch copy of the config. It renders immediately and proves the markup works.

### Preview in a nested niri instead of locking your session

Run hyprlock inside a nested niri, which gets its own Wayland socket, screenshot it, then kill it:

```sh
niri -c <minimal.kdl> -- hyprlock -c <config>    # nested niri, own wayland-N socket
WAYLAND_DISPLAY=wayland-N grim shot.png          # capture the real render
WAYLAND_DISPLAY=wayland-N wtype "abcde"          # type characters to see the dots
```

Use a minimal niri config for the nested one; your real one will start a second copy of your shell. The nested output size is whatever size the outer niri gives the window, and `output "winit" { mode ... }` is ignored. Fullscreening the nested window (`niri msg action fullscreen-window --id N`) sometimes gives a true 1920x1080.

## In this repo

- [`../.config/hypr/hyprlock.conf`](../.config/hypr/hyprlock.conf): shapes declared before labels, `letter_spacing` markup, `valign = top`
