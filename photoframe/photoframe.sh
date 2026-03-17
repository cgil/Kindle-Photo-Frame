#!/bin/sh

BASE_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd -P)
LOG_FILE="$BASE_DIR/photoframe.log"
PID_FILE="$BASE_DIR/pidfile"

# Load config (provides LOGGING, DELTA, PICTURE_DIR defaults)
[ -f "$BASE_DIR/config.sh" ] && . "$BASE_DIR/config.sh"

# Defaults if config.sh is missing or incomplete
[ -z "$LOGGING" ] && LOGGING=0
[ -z "$DELTA" ] && DELTA=86400
[ -z "$PICTURE_DIR" ] && PICTURE_DIR="/mnt/us/documents/pictures"

# Deep-sleep photoframe defaults (intentionally not configurable; "just works").
RTC_DEVICE=""
DEEP_RESUME_SETTLE_S=1
DEEP_RENDER_DEFER_US=5000000
DEEP_POST_DRAW_SLEEP_S=2

log()
{
	[ "$LOGGING" = "1" ] && echo "[$$] $(date): $1" >> "$LOG_FILE"
}

current_time()
{
	date +%s
}

rtc_wakealarm_path()
{
	echo "/sys/class/rtc/rtc${RTC_DEVICE}/wakealarm"
}

clear_wakealarm()
{
	[ -n "$RTC_DEVICE" ] || return 0
	wa=$(rtc_wakealarm_path)
	echo 0 > "$wa" 2>/dev/null || true
}

set_wakealarm_after()
{
	# $1 = seconds from now
	[ -n "$RTC_DEVICE" ] || return 1
	wa=$(rtc_wakealarm_path)
	now=$(current_time)
	end=$((now + $1))
	echo 0 > "$wa" 2>/dev/null || true
	echo "$end" > "$wa" 2>/dev/null || true

	# Best-effort verification
	got=$(cat "$wa" 2>/dev/null || echo "")
	if [ "x$got" = "x$end" ]; then
		log "wakealarm set rtc${RTC_DEVICE}=${end} (in ${1}s)"
		return 0
	fi

	log "wakealarm set failed rtc${RTC_DEVICE} wanted=${end} got=${got}"
	return 1
}

suspend_to_mem()
{
	# Deep suspend. Returns when the device resumes (either via wakealarm or user).
	# Note: requires root (which we have).
	echo "mem" > /sys/power/state 2>/dev/null
}

powerd_set_int()
{
	# $1 = property, $2 = int value
	lipc-set-prop -i com.lab126.powerd "$1" "$2" 2>/dev/null
}

defer_suspend()
{
	# $1 = value (firmware-dependent units; commonly microseconds)
	lipc-set-prop -i com.lab126.powerd deferSuspend "$1" 2>/dev/null || true
}

render_inhibit()
{
	# Stronger than deferSuspend on some firmwares: explicitly inhibit suspend during rendering.
	# $1 = 1 enable, 0 disable
	if [ "$1" = "1" ]; then
		powerd_set_int preventAutoSuspend 1 || true
		powerd_set_int preventSuspend 1 || true
		powerd_set_int preventSleep 1 || true
	else
		powerd_set_int preventAutoSuspend 0 || true
		powerd_set_int preventSuspend 0 || true
		powerd_set_int preventSleep 0 || true
	fi
}

set_deep_sleep_inhibit()
{
	# Best-effort across firmwares: try a few known-ish knobs.
	# When enabled, keeps the Kindle from progressing from screensaver -> deep suspend,
	# so our userspace timer-based rotation keeps working.
	# Legacy shim: deep-sleep-only implementation now.
	# Keep this function as a no-op for compatibility with older flow.
	return 0
}

detect_rtc_device()
{
	for n in 0 1 2 3; do
		wa="/sys/class/rtc/rtc${n}/wakealarm"
		if [ -e "$wa" ]; then
			cat "$wa" >/dev/null 2>&1 && { RTC_DEVICE="$n"; log "using rtc${RTC_DEVICE} wakealarm"; return 0; }
		fi
	done
	log "ERROR: could not find usable rtc wakealarm (deep sleep rotation may not work)"
	return 1
}

if [ -f "$PID_FILE" ]; then
  pid=$(cat "$PID_FILE")
  if kill -0 "$pid" 2>/dev/null; then
    log "photoframe is already running pid=$pid"
    exit 1
  else
    log "starting photoframe base_dir=$BASE_DIR pid=$$"
    echo $$ > "$PID_FILE"
  fi
else
  log "starting photoframe base_dir=$BASE_DIR pid=$$"
  echo $$ > "$PID_FILE"
fi

changescreensaver()
{
	PICTURE_FILE="$PICTURE_DIR/$("$BASE_DIR/random_file.sh" "$PICTURE_DIR")"
	if [ -z "$PICTURE_FILE" ] || [ ! -f "$PICTURE_FILE" ]; then
		log "changescreensaver: invalid selection (picked='$PICTURE_FILE')"
		return 1
	fi
	log "changescreensaver $PICTURE_FILE"
	"$BASE_DIR/show.sh" "$PICTURE_FILE"
}

changescreensaver_with_backoff()
{
	# On PW3/5.x, blanket paints the stock screensaver after goingToScreenSaver.
	# We redraw multiple times with backoff to ensure our image is the last thing painted.
	# $1: "sync" or "async" (default async for legacy behavior)
	MODE="${1:-async}"
	_runner()
	{
		PICTURE_FILE="$PICTURE_DIR/$("$BASE_DIR/random_file.sh" "$PICTURE_DIR")"
		log "changescreensaver_with_backoff $PICTURE_FILE"
		if [ -z "$PICTURE_FILE" ] || [ ! -f "$PICTURE_FILE" ]; then
			log "changescreensaver_with_backoff: invalid selection (picked='$PICTURE_FILE')"
			exit 0
		fi

		draw_if_screensaver()
		{
			st=$(lipc-get-prop -s com.lab126.powerd state)
			# Accept screenSaver, readyToSuspend, suspended as valid states for drawing
			case "$st" in
				screenSaver*|readyToSuspend*|suspend*)
					"$BASE_DIR/show.sh" "$PICTURE_FILE"
					return 0
					;;
				*)
					log "skip draw (state=$st)"
					return 1
					;;
			esac
		}

		# First draw: immediate (only if still in screensaver)
		draw_if_screensaver || exit 0

		# Second draw: after 1 second
		sleep 1
		draw_if_screensaver || exit 0

		# Third draw: after 2 more seconds (3s total)
		sleep 2
		draw_if_screensaver || exit 0

		log "backoff redraws complete"
	}

	# In deep sleep mode, we MUST render synchronously; background rendering can be interrupted by suspend,
	# resulting in partially drawn images.
	if [ "$MODE" = "sync" ]; then
		_runner
	else
		(_runner) &
	fi
}

force_home()
{
	# Best effort: ask appmgrd to bring Home to foreground (forces a repaint).
	log "force_home"
	lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home 2>/dev/null \
		|| lipc-send-event com.lab126.appmgrd start app://com.lab126.booklet.home 2>/dev/null \
		|| true
}

# On PW3/5.x, RTC wakes don't work (known issue on MobileRead forums).
# Instead, we use lipc-wait-event with a timeout (-s). The Kindle stays in
# light sleep during screensaver mode, so processes can still run.
# When the timeout expires, we rotate the image if still in screensaver.
#
# Reference: https://www.mobileread.com/forums/showthread.php?t=235821

get_delta()
{
	# Use DELTA from config.sh (already loaded)
	echo $DELTA
}

IN_SCREENSAVER=0

deep_sleep_loop()
{
	# Assumes we've just entered screensaver and already drew the first image.
	# We'll schedule a kernel RTC wake, suspend deeply, and on resume draw a new image
	# if we're still in screensaver mode.
	while [ "$IN_SCREENSAVER" = "1" ]; do
		DELTA=$(get_delta)
		log "deep: scheduling next wake in ${DELTA}s"
		if ! set_wakealarm_after "$DELTA"; then
			log "deep: wakealarm failed; skipping suspend and retrying later"
			sleep "$DELTA"
			continue
		fi

		log "deep: suspending to mem"
		suspend_to_mem || true
		log "deep: resumed"

		# Give the UI/framebuffer a moment to settle and keep powerd from immediately suspending
		# while FBInk is drawing (common cause of partially rendered images).
		defer_suspend "$DEEP_RENDER_DEFER_US"
		sleep "$DEEP_RESUME_SETTLE_S"

		# If the user woke the device, we should stop rotating & clear the wakealarm.
		POWERD_STATE=$(lipc-get-prop -s com.lab126.powerd state 2>/dev/null)
		case "$POWERD_STATE" in
			screenSaver*|readyToSuspend*|suspend*)
				log "deep: still in screensaver (state=$POWERD_STATE) -> rotate"
				defer_suspend "$DEEP_RENDER_DEFER_US"
				render_inhibit 1
				# After the initial screensaver entry, we don't need the blanket backoff redraws.
				# In deep mode, extra redraw attempts can get interrupted and become the final (partial) paint.
				changescreensaver
				# Give the e-ink refresh time to complete before we suspend again.
				sleep "$DEEP_POST_DRAW_SLEEP_S"
				render_inhibit 0
				;;
			*)
				log "deep: left screensaver (state=$POWERD_STATE) -> stop deep loop"
				IN_SCREENSAVER=0
				clear_wakealarm
				force_home
				;;
		esac
	done
}

detect_rtc_device || true

while true; do
	DELTA=$(get_delta)
	log "deep: waiting for screensaver event"
	event=$(lipc-wait-event com.lab126.powerd goingToScreenSaver,outOfScreenSaver 2>&1)
	exit_code=$?

	log "event='$event' exit=$exit_code"

	case "$event" in
		*goingToScreenSaver*)
			log "-> goingToScreenSaver"
			IN_SCREENSAVER=1
			defer_suspend "$DEEP_RENDER_DEFER_US"
			render_inhibit 1
			changescreensaver_with_backoff sync
			sleep "$DEEP_POST_DRAW_SLEEP_S"
			render_inhibit 0
			# Deep sleep loop blocks until the user wakes the device.
			deep_sleep_loop
			;;
		*outOfScreenSaver*)
			log "-> outOfScreenSaver"
			IN_SCREENSAVER=0
			clear_wakealarm
			force_home
			;;
		*)
			;;
	esac
done
