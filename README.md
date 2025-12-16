# Kindle Photo Frame (PW3) — Ops & Maintenance Guide

This repo is a fork of `aesuli/Kindle-Photo-Frame`, adapted to run reliably on a **Kindle Paperwhite 3 (7th gen)** on **5.x firmware** as a low-power e-ink photo frame.

The goal of this README is not “how it worked upstream on a Kindle 4”, but **how _this_ repo is laid out and how to operate it in the future when we’ve forgotten everything**.

<img src="photoframe.jpg" alt="Photoframe" width="30%" height="auto">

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

- **Copy your local pictures folder to the Kindle**: updates `/mnt/us/documents/pictures/` (what the frame displays).

```bash
scp -r /Users/carlos/playground/Kindle-Photo-Frame/pictures/ root@kindle:/mnt/us/documents/
```

## Day-to-day usage (no SSH)

From the Kindle UI (KUAL/Scriptlet):

- Run **“Toggle Photoframe”**:
  - If photoframe is stopped → it starts, returns to Home, then sleeps after ~1s so a photo shows immediately.
  - If photoframe is running → it stops and returns to Home.

## How it works (PW3 notes)

On PW3/5.x, there are three quirks we had to solve:

1. **RTC wakes don't work**

- The original upstream approach used `lipc-set-prop -i com.lab126.powerd rtcWakeup` to schedule wake-from-sleep. This doesn't work on PW3/5.x firmware ([MobileRead thread](https://www.mobileread.com/forums/showthread.php?t=235821)).
- Fix: Instead, we use `lipc-wait-event -s $DELTA` (timeout). The Kindle stays in light sleep during screensaver mode, so processes can still run. When the timeout expires, we rotate the image.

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

## (Historical) Upstream notes

The remainder of the original upstream README is kept below for reference/provenance. Note: the original implementation used RTC wakes which worked on Kindle 4 but **do not work on PW3/5.x firmware**.

### Jailbreak

Running a photoframe software on the the Kindle required to jailbreak it (please read the [DISCLAIMER](#DISCLAIMER) again) and ssh access. I followed [the steps reported here](https://gist.github.com/estysdesu/c90478aac75b732820be6720254aeda7), which are mainly based on [this wiki page](https://wiki.mobileread.com/wiki/Kindle4NTHacking). The part on recovering the root password using [this website](https://www.sven.de/kindle/) was a key information the get ssh/scp access to the device.

### FBInk

The key element of the photoframe is [NiLuJe's FBInk tool](https://github.com/NiLuJe/FBInk), which is able to show almost any image on the eink display. Great work!

I [downloaded the FBInk binaries for Kindle here](https://www.mobileread.com/forums/showthread.php?t=299620).
Using scp I created a `fbink` subdirectory in the `/mnt/us/` directory on the Kindle.
I copied the content of the zip file in that `fbink` directory.
From a ssh console I created a symlink to the executables in the `/usr/local/bin` directory:

```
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

```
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

The original implementation used a `NO_LOGGING` file. This repo now uses a `LOGGING` flag in `config.sh`.
