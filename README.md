# Kindle Photo Frame (PW3)

This repo aims to reliably turn a **Kindle Paperwhite 3 (7th gen)** on **5.x firmware** into a low-power e-ink photo frame with revolving photos.

![Photoframe](photoframe-preview.jpg)

## Before You Start

This project assumes your Kindle is already jailbroken and reachable over SSH. Jailbreak steps vary by model and firmware, so please use current community guides for your exact device. Proceed at your own risk; this repo cannot take responsibility for bricked devices, lost service access, or warranty issues.

## Requirements

- Jailbroken Kindle Paperwhite 3 (7th gen) on 5.x firmware
- SSH access as `root`
- FBInk available at `/usr/local/bin/fbink`
- Optional: `rsync` on both your computer and the Kindle for delete-aware runtime syncs

## Quick Start

If you already have an `ssh kindle` alias, you can skip the `KINDLE_HOST` export below.

1. Point the helper scripts at your Kindle:

```bash
export KINDLE_HOST=192.168.15.244
```

2. Install or redeploy the runtime and Toggle Scriptlet:

```bash
./tools/install_photoframe_to_kindle.sh
```

3. Prepare pictures for the PW3 screen:

```bash
./tools/resize_pictures_for_pw3.sh
```

4. Sync the processed pictures:

```bash
./tools/sync_pictures_to_kindle.sh
```

5. On the Kindle, run **Toggle Photoframe** from KUAL/Scriptlet.

## Connection And Path Defaults

The helper scripts derive local repo paths automatically and use these remote defaults unless you override them with environment variables or CLI flags:

- Host/user: `root@kindle`
- Kindle userstore: `/mnt/us`
- Runtime: `/mnt/us/photoframe`
- Pictures: `/mnt/us/documents/pictures`
- Scriptlet: `/mnt/us/documents/Toggle Photoframe.sh`

Useful environment overrides:

- `KINDLE_HOST`
- `KINDLE_USER`
- `KINDLE_USERSTORE`
- `KINDLE_PHOTOFRAME_DIR`
- `KINDLE_PICTURES_DIR`
- `KINDLE_SCRIPTLET_PATH`

## Optional SSH Config

If you prefer `ssh kindle`, add an SSH config entry like this:

```sshconfig
Host kindle
  HostName 192.168.15.244
  User root
```

Adjust `HostName` to your Kindle IP or hostname. USB networking often uses `192.168.15.244`.

## What Gets Installed On The Kindle

Everything lives on the userstore at `/mnt/us` (the USB-visible drive).

- **Photoframe runtime**: `/mnt/us/photoframe/`
  - `photoframe.sh`: main event loop
  - `config.sh`: configuration file
  - `show.sh`: draws an image full-screen via FBInk
  - `random_file.sh`: chooses a random file from the pictures directory
  - `start.sh`: safe start wrapper
  - `stop.sh`: robust stop wrapper
  - `photoframe.log`: runtime log when `LOGGING=1`
  - `photoframe.daemon.log`: stdout/stderr from the background daemon
- **Pictures folder**: `/mnt/us/documents/pictures/`
- **Scriptlet / KUAL entry**: `/mnt/us/documents/Toggle Photoframe.sh`

## Deployment Helpers

First-time install or straightforward redeploy:

```bash
./tools/install_photoframe_to_kindle.sh
```

This helper:

- copies `photoframe/` to the Kindle
- creates the remote pictures directory if needed
- installs `Toggle Photoframe.sh`
- sets execute bits on the runtime scripts and scriptlet

Delete-aware runtime sync for later updates (requires `rsync` on both ends):

```bash
./tools/sync_photoframe_to_kindle.sh
```

By default this keeps the Kindle's `config.sh` if one already exists. To force the repo version too:

```bash
./tools/sync_photoframe_to_kindle.sh --with-config
```

Delete-aware picture sync:

```bash
./tools/sync_pictures_to_kindle.sh
```

Dry-run picture sync:

```bash
./tools/sync_pictures_to_kindle.sh --dry-run
```

By default the picture sync only manages files matching `img_processed_*.jpg`, so it will not delete unrelated files in the remote pictures folder.

## Day-to-day usage (no SSH)

From the Kindle UI (KUAL/Scriptlet):

- Run **“Toggle Photoframe”**:
  - If photoframe is stopped → it starts, returns to Home, then sleeps after ~1s so a photo shows immediately.
  - If photoframe is running → it stops and returns to Home.

## How it works (PW3 notes)

On PW3/5.x, there are a few quirks we had to solve:

1. **Deep sleep pauses userland processes (so naive timers stop)**

- If you rely on a userspace `sleep $DELTA` loop, it works briefly and then stops once the Kindle enters deep suspend.
- Fix: we embrace deep sleep and use the **kernel RTC wakealarm** to wake periodically, then suspend again:
  - set `/sys/class/rtc/rtc*/wakealarm`
  - suspend via `echo mem > /sys/power/state`
  - on resume (RTC wake), rotate the image
- This general approach is discussed in the MobileRead “Wake up from sleep” thread: [MobileRead thread](https://www.mobileread.com/forums/showthread.php?t=235821&page=3).

2. **First-sleep overwrite race with `blanket`**

- The system screensaver service (`blanket`) may paint a stock screensaver image _after_ `goingToScreenSaver`.
- Fix: on `goingToScreenSaver`, we draw the photo multiple times with backoff (0s, +1s, +3s) so our final draw "wins".

3. **Wake → "blank white screen" instead of Home**

- After drawing via FBInk, waking the Kindle could land on a blank UI (status bar only).
- Fix: on `outOfScreenSaver`, we force the Home booklet to the foreground:
  - `lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home`

## Configuration

All settings are in `/mnt/us/photoframe/config.sh`:

```sh
# Logging: 1 = enabled, 0 = disabled
LOGGING=1

# Rotation interval in seconds (default: 86400 = 24 hours)
DELTA=86400

# Pictures directory
PICTURE_DIR="/mnt/us/documents/pictures"
```

### Common intervals

- `300` = 5 minutes
- `3600` = 1 hour
- `86400` = 24 hours (default)

### Logging

- Set `LOGGING=1` in config.sh to enable, `LOGGING=0` to disable.
- Logs go to `/mnt/us/photoframe/photoframe.log`.
- FBInk output goes to `/mnt/us/photoframe/fbink.log`.
- Daemon stdout/stderr goes to `/mnt/us/photoframe/photoframe.daemon.log`.

## Debug / troubleshooting quick commands

```bash
ssh kindle "ps aux | grep '[p]hotoframe.sh' || true"
ssh kindle "tail -80 /mnt/us/photoframe/photoframe.log"
ssh kindle "tail -80 /mnt/us/photoframe/photoframe.daemon.log"
ssh kindle "cat /mnt/us/photoframe/config.sh"
```

## FBInk (display rendering)

This project assumes FBInk is installed separately and available at `/usr/local/bin/fbink`.

`show.sh` uses FBInk to draw the current image full screen.

## Autostart (optional; advanced)

Upstream suggests modifying `/etc/init.d/boot_finished` to autostart on boot.
This still works on many devices, but it touches the rootfs (riskier). Treat this as optional and do it only once everything else is stable.

## Credits / Upstream

Original project concept was inspired by [Andrea Esuli](https://esuli.it). The upstream README described the original Kindle 4 implementation and the general event-driven approach that inspired the updated methodology for the PW3.

FBInk is by NiLuJe: [NiLuJe/FBInk](https://github.com/NiLuJe/FBInk).

---

## Preparing photos on macOS (resize + optional “styles”)

This repo includes a macOS helper script to prep images for PW3’s screen resolution (**1072×1448**) and optionally apply a consistent look across your whole set.

### Basic resize/crop (no style)

```bash
./tools/resize_pictures_for_pw3.sh
```

- Drop originals into `pictures-tmp/`
- Processed JPEGs land in `pictures/` (ready to `scp` to the Kindle)

### Pick a style/effect (optional)

List available styles:

```bash
./tools/resize_pictures_for_pw3.sh --list-styles
```

Apply a style to every image in the batch:

```bash
./tools/resize_pictures_for_pw3.sh --style ink
./tools/resize_pictures_for_pw3.sh --style ink_wash
./tools/resize_pictures_for_pw3.sh --style brush
./tools/resize_pictures_for_pw3.sh --style litho
./tools/resize_pictures_for_pw3.sh --style eink
```

Notes:

- **`eink`** requires **ImageMagick** (`magick`/`convert`). Install with `brew install imagemagick`.
- **`ink`**, **`ink_wash`**, **`brush`**, and **`litho`** require **Python + OpenCV** (`pip3 install opencv-python pillow numpy`):
  - **`ink`**: clean black lines on white, minimal tone (architectural sketch feel)
    - Defaults: `INK_TONE=1 INK_KERNEL=3 INK_CANNY_LOW=60 INK_CANNY_HIGH=150 INK_TONE_MIN=200 INK_TONE_MAX=255`
  - **`ink_wash`**: strong edges + visible tonal depth/shading (watercolor illustration feel)
    - Defaults: `INK_TONE=1 INK_KERNEL=3 INK_CANNY_LOW=60 INK_CANNY_HIGH=150 INK_TONE_MIN=120 INK_TONE_MAX=240`
  - **`brush`**: soft, organic lines (sumi-e / charcoal feel; great for nature, animals, portraits)
    - Defaults: `BRUSH_TONE=1 BRUSH_KERNEL=3 BRUSH_CANNY_LOW=70 BRUSH_CANNY_HIGH=140 BRUSH_SOFTEN=5 BRUSH_TONE_MIN=180 BRUSH_TONE_MAX=255`
    - Uses elliptical dilation kernel for more natural, tapered lines
  - **`litho`**: lithograph / charcoal shading (gritty, velvety texture; great for faces, buildings, nature)
    - Defaults: `LITHO_BILATERAL_D=9 LITHO_BILATERAL_SIGMA=75 LITHO_CLAHE_LIMIT=3.0 LITHO_CLAHE_GRID=8 LITHO_GRAIN=6`
    - Uses bilateral filter (edge-preserving smoothing) + CLAHE (local contrast) + edge emphasis + subtle paper grain
  - Tuning knobs (use prefix `INK_*`, `BRUSH_*`, or `LITHO_*` depending on style):
    - `*_KERNEL` (line thickness; increase for bolder lines)
    - `*_CANNY_LOW`/`*_CANNY_HIGH` (lower for softer; raise for crisper edges)
    - `*_TONE_MIN`/`*_TONE_MAX` (tone range: lower = darker/more visible; higher = lighter/fainter)
    - `*_SOFTEN` (final blur strength; higher = softer lines)
- Output filenames include the style tag (e.g. `img_processed_brush_ab12.jpg`) so different styles won't overwrite each other.
