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

  - `photoframe.sh`: main event loop (listens to powerd events, schedules rtc wakeups)
  - `show.sh`: draws an image full-screen via FBInk
  - `random_file.sh`: chooses a random file from the pictures directory
  - `start.sh`: safe start wrapper (avoids duplicates; redirects daemon output)
  - `stop.sh`: robust stop wrapper (kills orphan instances + listeners; clears wakealarm)
  - `delta.txt`: update interval in seconds
  - `NO_LOGGING`: when present, disables `photoframe.log` writes
  - `photoframe.log`: high-signal runtime events (only if `NO_LOGGING` is absent)
  - `photoframe.daemon.log`: stdout/stderr from the background daemon (prevents errors being “painted” by Scriptlets)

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

If you’ve set up your SSH alias (see above), the same commands become:

```bash
scp -r /Users/carlos/playground/Kindle-Photo-Frame/photoframe kindle:/mnt/us/
scp "/Users/carlos/playground/Kindle-Photo-Frame/Toggle Photoframe.sh" kindle:"/mnt/us/documents/Toggle Photoframe.sh"
ssh kindle "chmod +x /mnt/us/photoframe/*.sh '/mnt/us/documents/Toggle Photoframe.sh'"
ssh kindle "mkdir -p /mnt/us/documents/pictures"
```

## How to start/stop Photoframe (the two supported ways)

### 1) From the Kindle UI (recommended: Toggle Scriptlet)

Install location:

- `/mnt/us/documents/Toggle Photoframe.sh`

Usage:

- Run **“Toggle Photoframe”**:
  - If photoframe is stopped → it starts, returns to Home, then sleeps after ~1s so a photo shows immediately.
  - If photoframe is running → it stops and returns to Home.

### 2) Via SSH (manual start/stop)

Start:

```bash
ssh kindle "/mnt/us/photoframe/start.sh"
```

Stop:

```bash
ssh kindle "/mnt/us/photoframe/stop.sh"
```

Check if it’s running:

```bash
ssh kindle "cat /mnt/us/photoframe/pidfile 2>/dev/null; ps aux | grep '[p]hotoframe.sh' || true"
```

### Notes on “sleeping” after start

- When you start via the **Toggle Scriptlet**, it auto-sleeps after ~1s so you immediately see a photo.
- When you start via **SSH**, `start.sh` will **not** auto-sleep unless you create:
  - `/mnt/us/photoframe/AUTO_SLEEP`

## How it works (PW3 notes)

On PW3/5.x, there are two real-world quirks we had to solve:

1. **First-sleep overwrite race with `blanket`**

- The system screensaver service (`blanket`) may paint a stock screensaver image _after_ `goingToScreenSaver`.
- Fix: on `goingToScreenSaver`, we draw the same chosen photo multiple times with backoff (0s, +1s, +3s) so our final draw “wins”.

2. **Wake → “blank white screen” instead of Home**

- After drawing the screensaver via FBInk, waking the Kindle could land on a blank UI (status bar only), especially when launched from Scriptlets.
- Fix: when the device leaves screensaver (`outOfScreenSaver` / `exitingScreenSaver` on PW3), we force the Home booklet to the foreground:
  - `lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home`

## Configuration

### Pictures directory

- `/mnt/us/documents/pictures`

### Update interval (rotation frequency)

The interval is stored in:

- `/mnt/us/photoframe/delta.txt` (seconds)

Examples:

- `300` = 5 minutes
- `3600` = 1 hour
- `86400` = 1 day

### Logging

- Logging is enabled when `/mnt/us/photoframe/NO_LOGGING` is **absent**.
- Relevant events go to `/mnt/us/photoframe/photoframe.log`.
- Daemon stdout/stderr always goes to `/mnt/us/photoframe/photoframe.daemon.log` (so errors don’t appear on-screen).

## Debug / troubleshooting quick commands

```bash
ssh kindle "ps aux | grep '[p]hotoframe.sh' || true"
ssh kindle "tail -80 /mnt/us/photoframe/photoframe.log"
ssh kindle "tail -80 /mnt/us/photoframe/photoframe.daemon.log"
ssh kindle "cat /sys/class/rtc/rtc0/wakealarm"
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

Upstream fork reference: `https://github.com/aesuli/Kindle-Photo-Frame`
