#!/bin/sh
# Builds swaybg-desktops (swaybg 1.2.2 + per-desktop pictures, see the top of main.c)
# and installs it to ~/.local/bin. Needs only gcc and the libraries swaybg itself uses.
set -eu
cd "$(dirname "$0")"; mkdir -p build
P=$(pkg-config --variable=pkgdatadir wayland-protocols)
for x in "$P/stable/xdg-shell/xdg-shell.xml" "$P/stable/viewporter/viewporter.xml" \
	"$P/staging/single-pixel-buffer/single-pixel-buffer-v1.xml" \
	"$P/staging/fractional-scale/fractional-scale-v1.xml" wlr-layer-shell-unstable-v1.xml; do
	b=build/$(basename "$x" .xml)
	wayland-scanner client-header "$x" "$b-client-protocol.h"
	wayland-scanner private-code "$x" "$b-protocol.c"
done
L="wayland-client cairo gdk-pixbuf-2.0"
gcc -std=c11 -O2 -Wall -Wextra -Wno-unused-parameter ${CFLAGS:-} -D_POSIX_C_SOURCE=200809L -DHAVE_GDK_PIXBUF=1 \
	-DSWAYBG_VERSION='"1.2.2-desktops"' -Iinclude -Ibuild $(pkg-config --cflags $L) \
	*.c build/*.c -o build/swaybg-desktops $(pkg-config --libs $L) -lm -lrt
[ "${1:-}" = --no-install ] || install -Dm755 build/swaybg-desktops "$HOME/.local/bin/swaybg-desktops"
