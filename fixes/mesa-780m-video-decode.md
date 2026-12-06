# HEVC VAAPI decode aborts in libgallium, and YouTube AV1 shows pink blocks (Radeon 780M, Mesa)

Applies to: Radeon 780M (radeonsi, Phoenix) with Mesa 26.1.x; HEVC crash seen on Mesa 26.1.2 with kernel 7.0.12-cachyos; AV1 tint seen on Mesa 26.1.7 with kernel 7.1.8 and Chrome 151.

## What you see

Two separate problems on the same iGPU:

- **HEVC.** A media player using VAAPI hardware decode for HEVC aborts with `SIGABRT` from inside `libgallium`, in the VAAPI decode path. I reproduced it at both 4K and 1080p. H.264 VAAPI is fine.
- **AV1 in Chrome.** On YouTube (4K AV1), random blocky pink or magenta tint patches appear in the video.

## Why

I did not find a root cause; both look like Mesa driver bugs on this GPU. A Mesa update or downgrade is the real fix.

Things I tried for the AV1 tint that did nothing:

- Removing `--enable-zero-copy`.
- Removing `VaapiVideoDecodeLinuxGL` from the flags: on Chrome 151 hardware decode is on by default with `--ignore-gpu-blocklist`, and `chrome://media-internals` still showed `VaapiVideoDecoder`.
- Disabling `Dav1dVideoDecoder` or `VaapiAV1Decoder` through feature flags changed nothing either.

Software HEVC at 4K also crashed once for me, in ffmpeg (`ff_hevc_set_new_ref`, heap abort). 1080p software HEVC was stable.

## Fix

**HEVC:** turn off VAAPI for HEVC in the player (in mine it is a setting, `videoplayer.usevaapihevc=false`) so it decodes on the CPU, and cap HEVC at 1080p. On the Ryzen 7 7840HS, 1080p HEVC in software used about 40% of one core.

**Chrome AV1:** the fix I confirmed is to turn off accelerated video decode in `chrome-flags.conf`:

```
--disable-accelerated-video-decode
```

Video then decodes in software (dav1d). It costs CPU and battery.

Later the same day I moved to a gentler setup: hardware decode back on, and a small unpacked extension for youtube.com that makes the page report AV1 as unsupported, so YouTube serves VP9. 4K VP9 through `VaapiVideoDecoder` showed no tint, which points at AV1 specifically. The extension has to be loaded from `chrome://extensions` (Chrome 151 had no `--load-extension`). If the tint comes back, add the `--disable-accelerated-video-decode` flag again. The flags file in this repo is the state after that switch, so it does not contain that flag.

I have not checked whether other VAAPI users (for example mpv with `--hwdec=vaapi`, or Firefox) hit the same abort. If HEVC hardware decode misbehaves anywhere else on this GPU, suspect the driver first.

## In this repo

- [`../.config/chrome-flags.conf`](../.config/chrome-flags.conf): current Chrome flags
