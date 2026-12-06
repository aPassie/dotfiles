# Fixes

Write-ups of real problems I ran into on this desktop (niri, Quickshell, an AMD + NVIDIA laptop) and how I solved them. Each one stands alone: symptom, cause, fix, and where the files are in this repo. You do not need the rest of the setup to use them.

| Problem | Write-up |
|---|---|
| niri has no mirror mode, and `niri msg output` changes vanish on reload | [niri-mirror-displays.md](niri-mirror-displays.md) |
| Quickshell screenshot / screen record crashes on Qt 6.11 | [quickshell-region-selector-qt611.md](quickshell-region-selector-qt611.md) |
| Laptop randomly idles at ~25 W instead of ~9 W (iGPU + dGPU) | [hybrid-gpu-25w-idle-race.md](hybrid-gpu-25w-idle-race.md) |
| Turning an NVIDIA dGPU on for CUDA or HDMI on niri without hangs | [dgpu-compute-toggle-niri.md](dgpu-compute-toggle-niri.md) |
| Screen goes black about a minute after unlocking (hypridle + hyprlock) | [hypridle-blanks-after-unlock.md](hypridle-blanks-after-unlock.md) |
| KDE file picker on niri without breaking screen sharing | [xdg-portal-kde-on-niri.md](xdg-portal-kde-on-niri.md) |
| Frosted blur patch left behind after closing a Quickshell panel | [quickshell-blur-ghost.md](quickshell-blur-ghost.md) |
| Ethernet loses its routes minutes after plugging in while Wi-Fi is on | [ethernet-drops-with-wifi-arp.md](ethernet-drops-with-wifi-arp.md) |
| hyprlock font size, positions, shapes, letter-spacing and `#` in colours | [hyprlock-config-gotchas.md](hyprlock-config-gotchas.md) |
| HEVC VAAPI abort and pink AV1 blocks on a Radeon 780M | [mesa-780m-video-decode.md](mesa-780m-video-decode.md) |
| Per-app power in watts from RAPL | [rapl-battery-consumers.md](rapl-battery-consumers.md) |

Hardware-specific details (ACPI paths, PCI addresses) are for a Lenovo Legion Slim 5 16APH8 and will differ on your machine; the approach is what carries over.
