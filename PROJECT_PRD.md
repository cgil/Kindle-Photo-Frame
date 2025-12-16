# PRD: Kindle E-Ink Photo Frame (PW3)

## Project Overview

We are converting a jailbroken **Kindle Paperwhite 3 (7th generation)** into a **low-power, e-ink photo frame**.
The device should periodically display photos from a user-managed folder, sleep deeply between updates, and be operable without SSH once configured.

We are **not building from scratch**. The project will start from a fork of:

- https://github.com/aesuli/Kindle-Photo-Frame which has already been forked and is the starting code within this repo.

That repository already solves the hardest problems (FBInk rendering, RTC wakeups, deep sleep). Our work is to adapt, harden, and productize it for our specific device, workflow, and expectations.

This document is intended to be a PRD for you the developer.

---

## Goals

### Primary Goals

- Display photos on a Kindle PW3 in full screen e-ink.
- Rotate photos on a configurable interval.
- Sleep deeply between rotations for strong battery life.
- Allow adding or removing photos via USB or Wi-Fi.
- Require no SSH for day-to-day use once configured.
- Be stable enough to run unattended like an appliance.

---

## Success State (What “Done” Looks Like)

When the project is complete:

- A developer or user can:
  - Drop images into a known folder on the Kindle.
  - Set the rotation interval via a simple config file.
  - Start or stop the photo frame via a Scriptlet or KUAL entry.
- The Kindle:
  - Displays one image at a time, full screen.
  - Sleeps between updates and wakes via RTC only.
  - Does not rapidly drain battery.
  - Does not require SSH access to operate.
- Optional:
  - The frame can auto-start on boot if desired.

---

## Current State (As of Handoff)

### Hardware

- Kindle Paperwhite 3 (7th gen)
- Screen resolution: 1072 × 1448

### Firmware / Jailbreak

- Firmware: 5.16.2.1.1
- Jailbreak: WinterBreak
- KUAL installed
- KindleForge installed

### Networking / Access

- usbnetwork installed
- OpenSSH enabled
- SSH works over:
  - USB networking
  - Wi-Fi
- SSH authentication via ed25519 keys
- Canonical key location:
  - `/mnt/us/usbnet/etc/authorized_keys`

### Tools Available On Device

- FBInk (bundled with usbnetwork)
- Standard busybox shell tools
- RTC wakealarm support
- lipc sleep controls

---

## Baseline Source (Fork Target)

We are starting from:

- **aesuli/Kindle-Photo-Frame**

This repo already provides:

- Sleep hook integration
- RTC wake handling
- FBInk image display
- Image rotation logic
- Interval configuration via file
- Guidance for auto-start on boot

The fork should keep upstream logic intact as much as possible and layer changes cleanly.

---

## High-Level Architecture

### 1. Image Storage

- Images live on the userstore (`/mnt/us`).
- Default upstream path is `/mnt/us/documents/pictures`.
- We may consolidate to `/mnt/us/photoframe/pictures` for cleanliness.
- Images are discovered dynamically on each rotation.

### 2. Rendering

- FBInk is used for all screen updates.
- One image per rotation.
- Optional periodic full refresh to reduce ghosting.

### 3. Rotation Engine

- Triggered on sleep and RTC wake.
- Flow:
  1. Select next image (random or sequential).
  2. Render image via FBInk.
  3. Schedule next RTC wake.
  4. Return device to sleep.
- Wake reason is checked to avoid rotating on user-initiated wake.

### 4. Control Surface

- Scriptlets and or KUAL entries to:
  - Start the photo frame loop.
  - Stop it cleanly.
- No SSH required after setup.

---

## Possible Concrete Next Steps for Developer

### Phase 1: Baseline Validation

1. Fork `aesuli/Kindle-Photo-Frame` (done, this current repo).
2. Copy repo contents to the Kindle userstore as documented.
3. Use the repo **unmodified** to:
   - Place test images in the expected pictures folder.
   - Set a short interval.
   - Confirm rotation, sleep, and wake behavior works on PW3.

Deliverable:

- Confirmation that the stock repo works on our device.

---

### Phase 2: Configuration Cleanup

1. Decide and standardize the picture directory:
   - Either keep upstream default or move to `/mnt/us/photoframe/pictures`.
2. Centralize configuration:
   - Rotation interval.
   - Random vs sequential.
   - Full refresh cadence.
3. Avoid requiring edits to system files during iteration.

Deliverable:

- Clear config file(s) with documented options.

---

### Phase 3: Control and UX

1. Add:
   - `start.sh`
   - `stop.sh`
2. Create Scriptlets under `/mnt/us/documents/`:
   - “Start Photo Frame”
   - “Stop Photo Frame”
3. Ensure clean shutdown (no orphaned loops).

Deliverable:

- Photo frame can be started and stopped from Kindle UI.

---

### Phase 4: Hardening and Polish

1. Add logging under `/mnt/us/photoframe/logs`.
2. Handle edge cases:
   - No images present.
   - Corrupt images.
3. Optional:
   - Auto-start on boot (clearly documented, optional).
   - Quiet hours or overnight pause.

Deliverable:

- Stable, low-maintenance behavior.

---

## Acceptance Criteria

- Image rotation works reliably for hours or days.
- Battery drain is slow and predictable.
- No need for SSH during normal operation.
- Adding or removing images does not require restarting the Kindle.
- The fork is understandable and maintainable by another developer.

---

## Out of Scope (For Now)

- Color dithering or artistic filters.
- Support for other Kindle models.

---

## Notes for Developer

- Assume this device should behave like an appliance, not a dev kit.

---

## Handoff Summary

You are starting with:

- A working jailbroken Kindle with SSH access.
- A proven upstream photo frame implementation.
- Clear goals and constraints.

Your job is to **adapt, not reinvent**, and deliver a clean, stable photo frame experience.

---

## Current Status & Next Steps

### What's Been Done

✅ **Phase 1 Progress:**

- Fork from `aesuli/Kindle-Photo-Frame` completed
- Base scripts deployed to local repository:
  - `photoframe.sh` - main event loop with PID file management
  - `show.sh` - FBInk rendering with battery indicator
  - `random_file.sh` - image selection logic
  - `delta.txt` - update interval (currently 97200 seconds = 27 hours)
  - Logging controlled via `config.sh` (`LOGGING=1|0`)

### Current State Assessment

**Working:**

- Core architecture is in place from upstream
- PID file management prevents duplicate instances
- Event-driven model (goingToScreenSaver, resuming, readyToSuspend)
- RTC wakeup configuration
- Random image selection
- Battery level warning display (<10%)

**Needs Testing:**

- On-device validation (Phase 1 incomplete)
- Sleep/wake cycle behavior on PW3
- Image rendering quality and performance
- Battery life under real-world conditions

**Missing:**

- User-friendly start/stop controls
- Scriptlet integration for KUAL
- Centralized configuration file
- Error handling and logging
- Pictures directory setup documentation

---

## Immediate Next Steps (Prioritized)

### Step 1: Complete Phase 1 - Baseline Validation

**Goal:** Verify upstream code works on Kindle PW3

**Actions:**

1. Deploy photoframe scripts to device:

```bash
scp -r photoframe/ root@kindle:/mnt/us/
```

2. Create pictures directory on device:

```bash
ssh root@kindle "mkdir -p /mnt/us/documents/pictures"
```

3. Transfer test images (3-5 images):

   - Use USB connection or scp
   - Recommended: 800px on longest side for performance

4. Enable logging for testing: set `LOGGING=1` in `/mnt/us/photoframe/config.sh`.

5. Set short test interval (5 minutes = 300 seconds) in `config.sh` (`DELTA=300`):

```bash
echo "300" > photoframe/delta.txt
scp photoframe/delta.txt root@kindle:/mnt/us/photoframe/
```

6. Start photoframe manually:

```bash
ssh root@kindle "cd /mnt/us/photoframe && ./photoframe.sh &"
```

7. Test and observe:
   - Let Kindle go to sleep naturally
   - Verify image displays
   - Wait for RTC wake (5 min)
   - Check logs: `ssh root@kindle "cat /mnt/us/photoframe/photoframe.log"`
   - Test manual wake (should not change image)
   - Verify battery drain is acceptable

**Deliverable:** Documented confirmation that baseline functionality works.

---

### Step 2: Configuration Cleanup (Phase 2)

**Goal:** Make configuration user-friendly and centralized

**Actions:**

1. Create `photoframe/config.txt` with clear parameters:

```sh
PICTURE_DIR=/mnt/us/documents/pictures
UPDATE_INTERVAL=97200
RANDOM_MODE=1
FULL_REFRESH_INTERVAL=10
```

2. Refactor scripts to read from config file instead of hardcoded values

3. Add config validation on startup

4. Document all config options in README

**Deliverable:** Single config file with all user-adjustable settings.

---

### Step 3: Control Surface (Phase 3)

**Goal:** Enable start/stop without SSH

**Actions:**

1. Create `photoframe/start.sh`:

   - Check if already running
   - Start photoframe.sh in background
   - Provide user feedback

2. Create `photoframe/stop.sh`:

   - Read PID from pidfile
   - Kill process gracefully
   - Clean up pidfile
   - Clear any pending RTC alarms

3. Create Scriptlets in `/mnt/us/documents/`:

   - `Start Photoframe.sh` → calls start.sh
   - `Stop Photoframe.sh` → calls stop.sh

4. Test start/stop cycles thoroughly

**Deliverable:** Working KUAL/Scriptlet controls for start/stop.

---

### Step 4: Hardening (Phase 4)

**Goal:** Production-ready reliability

**Actions:**

1. Enhanced error handling:

   - Handle empty pictures directory
   - Handle corrupt/unsupported images
   - Graceful fallback to placeholder image

2. Improved logging:

   - Log rotation (keep last 100 lines)
   - Structured log format with timestamps
   - Log image change count, errors, battery levels

3. Add status script:

   - Show if running (PID)
   - Show last image displayed
   - Show next wake time
   - Show battery level

4. Edge case handling:

   - No images → display message
   - All images deleted during operation → display message
   - FBInk fails → retry logic

5. Documentation:
   - Update README with PW3-specific instructions
   - Add troubleshooting section
   - Document auto-start procedure clearly

**Deliverable:** Stable, production-ready photoframe.

---

### Step 5: Optional Enhancements

**Consider for future:**

- Sequential mode (vs random)
- Quiet hours (pause overnight)
- Image metadata display (filename, date)
- Full screen refresh every N images (reduce ghosting)
- Wi-Fi auto-disable on start (battery optimization)
- Status indicator on screen (small timestamp/battery)

---

## Success Metrics

Track these to confirm project completion:

- [ ] Photoframe runs continuously for 7+ days without intervention
- [ ] Battery lasts for expected duration (based on update interval)
- [ ] Images can be added/removed via USB without restart
- [ ] Start/stop works reliably from Kindle UI
- [ ] No SSH required for normal operation
- [ ] Logs show clean operation with no errors
- [ ] Documentation allows another person to replicate setup

---

## Risk Assessment

**Low Risk:**

- Upstream code is proven on similar devices
- Core functionality is straightforward
- Easy to test and iterate via SSH

**Medium Risk:**

- PW3-specific quirks may require adjustment
- RTC wakeup reliability unknown until tested
- Battery performance needs real-world validation

**Mitigation:**

- Start with short test intervals for quick iteration
- Keep logging enabled during testing phase
- Maintain SSH access for debugging
- Can always revert to manual operation if needed

---

## ACTIONABLE NEXT STEPS

The following steps are designed to be executed sequentially. Each step has clear acceptance criteria before moving to the next.

### Prerequisites Check

Before starting, verify:

- [x] Kindle PW3 is jailbroken and accessible via SSH
- [x] FBInk is installed at `/usr/local/bin/fbink`
- [x] You can connect via: `ssh root@kindle` (over USB or Wi-Fi)

---

### Step 1: Deploy and Validate Baseline (Phase 1)

**Objective:** Confirm the forked scripts work on the Kindle PW3.

**Actions:**

1. **Deploy photoframe directory to Kindle:**

   ```bash
   scp -r /Users/carlos/playground/Kindle-Photo-Frame/photoframe/ root@kindle:/mnt/us/
   ```

2. **Create pictures directory on device:**

   ```bash
   ssh root@kindle "mkdir -p /mnt/us/documents/pictures"
   ```

3. **Transfer 3-5 test images:**

   - Recommended: JPEG/PNG, longest side ~800px for performance
   - Via USB: Connect Kindle, copy to `documents/pictures/`
   - Or via SCP:

     ```bash
     scp test_image1.jpg test_image2.jpg root@kindle:/mnt/us/documents/pictures/
     ```

4. **Enable logging for testing:**

   ```bash
   ssh root@kindle "rm /mnt/us/photoframe/NO_LOGGING"
   ```

5. **Set short test interval (5 minutes = 300 seconds):**

   ```bash
   echo "300" > /Users/carlos/playground/Kindle-Photo-Frame/photoframe/delta.txt
   scp /Users/carlos/playground/Kindle-Photo-Frame/photoframe/delta.txt root@kindle:/mnt/us/photoframe/
   ```

6. **Make scripts executable:**

   ```bash
   ssh root@kindle "chmod +x /mnt/us/photoframe/*.sh"
   ```

7. **Start photoframe manually:**

   ```bash
   ssh root@kindle "cd /mnt/us/photoframe && ./photoframe.sh &"
   ```

8. **Test and validate:**

   - Let Kindle go to sleep naturally (press power button)
   - Verify image displays on screen
   - Wait 5 minutes for RTC wake
   - Check logs: `ssh root@kindle "cat /mnt/us/photoframe/photoframe.log"`
   - Test manual wake (should NOT change image, only RTC wake should)
   - Observe for 15-20 minutes with 2-3 automatic rotations

**Acceptance Criteria:**

- [ ] Image displays on screen when Kindle sleeps
- [ ] New image appears after 5-minute interval automatically
- [ ] Manual wake does not trigger image change
- [ ] Logs show clean operation with no errors
- [ ] Battery indicator appears if battery is below 10%

**Troubleshooting:**

- If no image: Check FBInk installation, check pictures exist
- If not waking: Check RTC wakeup support with `cat /sys/class/rtc/rtc0/wakealarm`
- Check pidfile: `ssh root@kindle "cat /mnt/us/photoframe/pidfile"`

---

### Step 2: Create User Control Scripts (Phase 3)

**Objective:** Enable start/stop without SSH access.

**Actions:**

1. **`photoframe/start.sh` (start service safely):**

   - Prevents duplicate runs via `pidfile` + `kill -0`.
   - Starts `/mnt/us/photoframe/photoframe.sh` in the background.
   - Prints friendly Scriptlet output (no FBInk UI drawing).
   - Optional: if you create `/mnt/us/photoframe/AUTO_SLEEP`, `start.sh` will auto-sleep after 1s (useful for testing via SSH; Scriptlet handles auto-sleep itself).

2. **`photoframe/stop.sh` (stop service robustly):**

   - Kills _all_ `photoframe.sh` processes (handles orphaned instances from earlier testing).
   - Kills orphan `lipc-wait-event -m com.lab126.powerd ...` listeners that can be left behind by shell pipelines.
   - Clears RTC wake alarm: `echo 0 > /sys/class/rtc/rtc0/wakealarm`
   - Removes `pidfile`.

3. **Single Scriptlet: `Toggle Photoframe.sh` (recommended):**

   We replaced separate Start/Stop Scriptlets with a single toggle Scriptlet that behaves like an appliance.

   - If photoframe is running → stop it.
   - If photoframe is not running → start it, return to Home, then sleep after 1 second so the photo appears immediately.
   - Uses `lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home` to avoid the “blank Scriptlet window” / “blank after wake” UI quirk on PW3.

   **Install:**

   ```bash
   scp "/Users/carlos/playground/Kindle-Photo-Frame/Toggle Photoframe.sh" root@kindle:"/mnt/us/documents/Toggle Photoframe.sh"
   ssh root@kindle "chmod +x '/mnt/us/documents/Toggle Photoframe.sh'"
   ssh root@kindle "chmod +x /mnt/us/photoframe/*.sh"
   ```

4. **PW3-specific behavior we implemented while validating Step 2:**

   - **First sleep overwrite race**: on PW3/5.x, `blanket` can paint the stock screensaver after `goingToScreenSaver`. We fixed this by drawing the same image multiple times with backoff (0s, +1s, +3s) in `photoframe.sh`.
   - **Wake → blank UI**: after an FBInk screensaver draw, waking could land on a “blank white page” instead of Home. We fixed this by forcing Home on `outOfScreenSaver` / `exitingScreenSaver` events and by returning to Home from the Scriptlet itself.

**Acceptance Criteria:**

- [ ] Toggle Scriptlet starts and stops photoframe reliably (no SSH required)
- [ ] Starting via Scriptlet sleeps within ~1s and shows a photo
- [ ] Waking via power button returns to Home (no “blank white screen”)
- [ ] Repeated start/stop does not leak processes (`ps | grep photoframe` stays clean)

---

### Step 3: Create Configuration File (Phase 2)

**Objective:** Centralize all configuration in one file.

**Actions:**

1. **Create `photoframe/config.txt`:**

   ```bash
   # Photoframe Configuration

   # Directory containing pictures to display
   PICTURE_DIR=/mnt/us/documents/pictures

   # Update interval in seconds
   # Examples: 300 (5 min), 3600 (1 hour), 86400 (1 day), 97200 (27 hours)
   UPDATE_INTERVAL=97200

   # Random mode: 1 = random, 0 = sequential (not yet implemented)
   RANDOM_MODE=1

   # Battery warning threshold (show warning when below this %)
   BATTERY_WARNING=10
   ```

2. **Update `photoframe.sh` to read config:**

   - Source the config file at the top
   - Replace hardcoded values with variables
   - Remove dependency on `delta.txt`

3. **Update `show.sh` to read config:**

   - Source the config file
   - Use `BATTERY_WARNING` threshold

4. **Test configuration:**

   - Change `UPDATE_INTERVAL` to 300 seconds
   - Restart photoframe
   - Verify new interval is used

**Acceptance Criteria:**

- [ ] All configuration in single `config.txt` file
- [ ] Scripts read from config file successfully
- [ ] Changing config and restarting photoframe uses new settings
- [ ] `delta.txt` is no longer needed (can be removed)

---

### Step 4: Improve Status and Logging (Phase 4 - Part 1)

**Objective:** Better visibility into photoframe state.

**Actions:**

1. **Enhance `status.sh` to show comprehensive status:**

   ```bash
   #!/bin/sh
   BASE_DIR=/mnt/us/photoframe
   PID_FILE=$BASE_DIR/pidfile
   LOG_FILE=$BASE_DIR/photoframe.log

   echo "=== Photoframe Status ==="

   if [ -f $PID_FILE ]; then
     pid=$(cat $PID_FILE)
     if kill -0 $pid 2>/dev/null; then
       echo "Status: RUNNING (PID: $pid)"
     else
       echo "Status: STOPPED (stale PID file)"
     fi
   else
     echo "Status: STOPPED"
   fi

   echo ""
   echo "Battery: $(lipc-get-prop com.lab126.powerd battLevel)%"
   echo "Power State: $(lipc-get-prop com.lab126.powerd state)"

   if [ -f /sys/class/rtc/rtc0/wakealarm ]; then
     alarm=$(cat /sys/class/rtc/rtc0/wakealarm)
     if [ -n "$alarm" ] && [ "$alarm" != "0" ]; then
       now=$(date +%s)
       remaining=$((alarm - now))
       echo "Next wake: in $remaining seconds"
     else
       echo "Next wake: not scheduled"
     fi
   fi

   if [ -f $LOG_FILE ]; then
     echo ""
     echo "Recent log entries:"
     tail -5 $LOG_FILE
   fi
   ```

2. **Add structured logging to `photoframe.sh`:**

   - Add timestamps to all log entries (already present)
   - Log configuration on startup
   - Log image count found
   - Log errors clearly

3. **Add log rotation:**

   - Keep last 200 lines of log
   - Rotate when log exceeds 500 lines

**Acceptance Criteria:**

- [ ] `status.sh` shows running state, battery, next wake time
- [ ] Logs are readable and informative
- [ ] Logs don't grow unbounded

---

### Step 5: Error Handling and Edge Cases (Phase 4 - Part 2)

**Objective:** Handle failure modes gracefully.

**Actions:**

1. **Handle empty pictures directory:**

   - Check if directory exists and has files before starting
   - Display error message on screen if no pictures found
   - Log the error

2. **Handle missing/corrupt images:**

   - Add error checking to FBInk output in `show.sh`
   - If image fails to load, try next image
   - Log failed images

3. **Add validation to `random_file.sh`:**

   - Return empty string if directory is empty
   - Handle spaces in filenames properly

4. **Create fallback/placeholder image:**

   - Simple text-based error display using FBInk
   - Shows when no images available

**Acceptance Criteria:**

- [ ] Photoframe doesn't crash with empty directory
- [ ] Failed image loads are handled gracefully
- [ ] User sees meaningful error messages
- [ ] Photoframe continues operating after errors

---

### Step 6: Production Deployment and Testing

**Objective:** Deploy for long-term use.

**Actions:**

1. **Set production interval:**

   - Update config to desired interval (e.g., 97200 seconds = 27 hours)
   - Deploy updated config

2. **Disable logging for production:** set `LOGGING=0` in `/mnt/us/photoframe/config.sh`.

3. **Restart photoframe:**

   ```bash
   ssh root@kindle "/mnt/us/photoframe/stop.sh && /mnt/us/photoframe/start.sh"
   ```

4. **Load final pictures:**

   - Add desired picture collection via USB
   - Remove test images

5. **Long-term validation (1 week minimum):**

   - Monitor battery drain
   - Check for any crashes or stuck states
   - Verify RTC wakeups work reliably
   - Test adding/removing images mid-operation

**Acceptance Criteria:**

- [ ] Photoframe runs continuously for 7+ days without intervention
- [ ] Battery life meets expectations based on interval
- [ ] Images can be changed without restarting Kindle
- [ ] No SSH access required for normal operation

---

### Step 7: Optional Enhancements

**Objective:** Add nice-to-have features.

Consider implementing:

1. **Auto-start on boot:**

   - Modify `/etc/init.d/boot_finished` as documented in README
   - Add photoframe start to `after_framework_start()` function
   - Test boot behavior

2. **Sequential mode (instead of random):**

   - Track last displayed image
   - Implement ordered traversal

3. **Wi-Fi auto-disable:**

   - Disable Wi-Fi after photoframe starts (battery optimization)
   - Re-enable when photoframe stops

4. **Quiet hours:**

   - Pause updates during specified hours
   - Resume normal schedule outside quiet hours

5. **Full refresh cadence:**

   - Force full screen refresh every N images
   - Reduces ghosting artifacts

---

## Success Checklist

Mark each item as you achieve it:

### Core Functionality

- [ ] Images display correctly on Kindle PW3 screen
- [ ] Automatic rotation works via RTC wakeup
- [ ] Manual wake does not trigger rotation
- [ ] Sleep/wake cycle is reliable

### User Experience

- [ ] Can start photoframe without SSH
- [ ] Can stop photoframe without SSH
- [ ] Can add/remove images via USB without restart
- [ ] Configuration is simple and documented

### Reliability

- [ ] Runs for 7+ days without issues
- [ ] Battery life is acceptable
- [ ] Handles empty directory gracefully
- [ ] Handles corrupt images gracefully
- [ ] Logs errors for troubleshooting

### Documentation

- [ ] README updated with PW3-specific instructions
- [ ] Configuration options documented
- [ ] Troubleshooting guide included
- [ ] Installation steps verified

---

## Current File Status

**Existing files in `/Users/carlos/playground/Kindle-Photo-Frame/photoframe/`:**

- ✅ `photoframe.sh` - Main event loop (working)
- ✅ `show.sh` - FBInk rendering (working)
- ✅ `random_file.sh` - Random file selection (working)
- ✅ `listen.sh` - Event listener utility
- ✅ `status.sh` - Basic status check (needs enhancement)
- ✅ `delta.txt` - Interval config (to be replaced by config.txt)
- ✅ `config.sh` - Centralized config (including logging flag)

**Files to create:**

- ⚠️ `start.sh` - User-friendly start script
- ⚠️ `stop.sh` - Clean shutdown script
- ⚠️ `config.txt` - Centralized configuration
- ⚠️ `/mnt/us/documents/Start Photoframe.sh` - KUAL scriptlet
- ⚠️ `/mnt/us/documents/Stop Photoframe.sh` - KUAL scriptlet

**Next immediate action:** Execute Step 1 to validate baseline functionality on device.
