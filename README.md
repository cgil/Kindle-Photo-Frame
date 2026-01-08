# Kindle Photo Frame (PW3) — Ops & Maintenance Guide

This repo is a fork of `aesuli/Kindle-Photo-Frame`, adapted to run reliably on a **Kindle Paperwhite 3 (7th gen)** on **5.x firmware** as a low-power e-ink photo frame.

The goal of this README is not “how it worked upstream on a Kindle 4”, but **how _this_ repo is laid out and how to operate it in the future when we’ve forgotten everything**.

![Photoframe](photoframe.jpg)

## DISCLAIMER

Please note that this repository is for informational purposes only.
I take no responsibility for any broken/bricked devices if you try to replicate the activity reported here.
If you choose to jailbreak your devices and install custom software on them it is your sole responsibility for any damages caused which are but not limited to, restricted access to cloud services, device instability, voiding warranties, and device inoperability.
If you replicate any of the actions reported in this repository you are doing it at your own risk.

## TL;DR (What’s installed where on the Kindle)

Everything lives on the userstore at `/mnt/us` (the USB-visible drive).

- **Photoframe runtime**: `/mnt/us/photoframe/`

  - `photoframe.sh`: main event loop (listens to powerd events, rotates photos on timer)
  - `config.sh`: configuration file (rotation interval, logging, pictures path)
  - `show.sh`: draws an image full-screen via FBInk
  - `random_file.sh`: chooses a random file from the pictures directory
  - `start.sh`: safe start wrapper (avoids duplicates; redirects daemon output)
  - `stop.sh`: robust stop wrapper (kills orphan instances + listeners)
  - `photoframe.log`: runtime events (when `LOGGING=1` in config.sh)
  - `photoframe.daemon.log`: stdout/stderr from the background daemon

- **Pictures folder**: `/mnt/us/documents/pictures/`

  - Add/remove images here (USB or scp). Changes take effect on next rotation.

- **Scriptlet / KUAL entry** (recommended single toggle):
  - `/mnt/us/documents/Toggle Photoframe.sh`

## Host SSH setup (“ssh kindle”)

We typically connect via `usbnetwork` or Wi‑Fi SSH. On the Kindle, keys usually live at:

- `/mnt/us/usbnet/etc/authorized_keys`

On your computer, add an SSH config entry so you can just run `ssh kindle`:

```sshconfig
Host kindle
  HostName 192.168.15.244
  User root
  IdentityFile ~/.ssh/id_ed25519
  IdentitiesOnly yes
```

Adjust `HostName` to your Kindle IP (USB networking often uses `192.168.15.244`).

## Installation / Deploy (from this repo to the Kindle)

Copy the photoframe folder to `/mnt/us` and install the Toggle Scriptlet:

```bash
scp -r /Users/carlos/playground/Kindle-Photo-Frame/photoframe root@kindle:/mnt/us/
scp "/Users/carlos/playground/Kindle-Photo-Frame/Toggle Photoframe.sh" root@kindle:"/mnt/us/documents/Toggle Photoframe.sh"
ssh root@kindle "chmod +x /mnt/us/photoframe/*.sh '/mnt/us/documents/Toggle Photoframe.sh'"
ssh root@kindle "mkdir -p /mnt/us/documents/pictures"
```

### Two handy `scp` commands (copy scripts + copy pictures)

- **Copy the photoframe scripts to the Kindle**: updates `/mnt/us/photoframe/` (the runtime scripts).

```bash
scp -r /Users/carlos/playground/Kindle-Photo-Frame/photoframe/ root@kindle:/mnt/us/
```

### Recommended: sync photoframe runtime (handles deletions)

Instead of `scp -r`, use the sync helper so removed/renamed files are also removed on the Kindle:

```bash
./tools/sync_photoframe_to_kindle.sh
```

By default this keeps the Kindle’s `/mnt/us/photoframe/config.sh` intact (device-specific). To overwrite config too:

```bash
./tools/sync_photoframe_to_kindle.sh --with-config
```

- **Copy your local pictures folder to the Kindle**: updates `/mnt/us/documents/pictures/` (what the frame displays).

```bash
scp -r /Users/carlos/playground/Kindle-Photo-Frame/pictures/ root@kindle:/mnt/us/documents/
```

### Recommended: sync pictures (no duplicates; deletes removed files)

Instead of `scp -r`, use the sync helper so the Kindle pictures folder stays an exact mirror of your processed set:

```bash
./tools/sync_pictures_to_kindle.sh
```

Dry-run (shows what would be deleted/uploaded):

```bash
./tools/sync_pictures_to_kindle.sh --dry-run
```

By default it only manages files matching `img_processed_*.jpg`, so it won’t delete unrelated files in `/mnt/us/documents/pictures/`.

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
- Daemon stdout/stderr goes to `/mnt/us/photoframe/photoframe.daemon.log`.

## Debug / troubleshooting quick commands

```bash
ssh kindle "ps aux | grep '[p]hotoframe.sh' || true"
ssh kindle "tail -80 /mnt/us/photoframe/photoframe.log"
ssh kindle "tail -80 /mnt/us/photoframe/photoframe.daemon.log"
ssh kindle "cat /mnt/us/photoframe/config.sh"
```

## FBInk (display rendering)

This project assumes FBInk is available at:

- `/usr/local/bin/fbink`

`show.sh` uses FBInk to draw the current image full screen.

## Autostart (optional; advanced)

Upstream suggests modifying `/etc/init.d/boot_finished` to autostart on boot.
This still works on many devices, but it touches the rootfs (riskier). Treat this as optional and do it only once everything else is stable.

## Credits / Upstream

Original project and concept by [Andrea Esuli](https://esuli.it). The upstream README described the original Kindle 4 implementation and the general event-driven approach.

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

## (Historical) Upstream notes

The remainder of the original upstream README is kept below for reference/provenance. Note: the original implementation used RTC wakes which worked on Kindle 4 but **do not work on PW3/5.x firmware**.

### Jailbreak

Running a photoframe software on the the Kindle required to jailbreak it (please read the [DISCLAIMER](#disclaimer) again) and ssh access. I followed [the steps reported here](https://gist.github.com/estysdesu/c90478aac75b732820be6720254aeda7), which are mainly based on [this wiki page](https://wiki.mobileread.com/wiki/Kindle4NTHacking). The part on recovering the root password using [this website](https://www.sven.de/kindle/) was a key information the get ssh/scp access to the device.

### FBInk

The key element of the photoframe is [NiLuJe's FBInk tool](https://github.com/NiLuJe/FBInk), which is able to show almost any image on the eink display. Great work!

I [downloaded the FBInk binaries for Kindle here](https://www.mobileread.com/forums/showthread.php?t=299620).
Using scp I created a `fbink` subdirectory in the `/mnt/us/` directory on the Kindle.
I copied the content of the zip file in that `fbink` directory.
From a ssh console I created a symlink to the executables in the `/usr/local/bin` directory:

```bash
cd /usr/local/bin
mntroot rw
ln -s /mnt/us/fbink/K3/bin/fbink fbink
ln -s /mnt/us/fbink/K3/bin/fbdepth fbdepth
mntroot ro
```

### Photoframe scripts

The photoframe application is just a bunch of shell scripts that:

- listens for the "going to sleep" event
- selects a random picture from the `picture` folder
- shows it using FBInk
- sets a RTC wakeup using for a given time interval

Whenever the Kindle wakes up, the script checks if it is caused by the RTC or not:

- if so, it triggers a picture update following the steps listed before
- if not, it means that the wakeup come from a human action and no action is taken

I copied the [`photoframe`](photoframe) directory of this repository in the `/mnt/us` directory of the Kindle.

### Picture folder

I created a `picture` folder in the `/mnt/us/documents` directory:

```bash
cd /mnt/us/documents
mkdir pictures
```

The pictures to be shown by Photoframe must be put here.

FBInk is able to show most of jpeg and png images.
No preprocessing is required, yet I scale down large images to have a longer side of 800 pixel, to reduce the time required to load the image.

Note that the path `/mnt/us/documents` corresponds to the root directory of the Kindle drive shown when connecting it to the computer.
I load and delete pictures using the USB connection.

Any change made to the content of the `picture` directory is effective at the next picture update, as the script checks the content of the directory every time it changes the picture.

### Update frequency (historical)

The original implementation stored the interval in `delta.txt`. This repo now uses `config.sh` instead.

### Logging (historical)

Logging is controlled by `LOGGING` in `config.sh` (there is no `NO_LOGGING` override).
