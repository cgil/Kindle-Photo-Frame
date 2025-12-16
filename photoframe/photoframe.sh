#!/bin/sh

BASE_DIR=$(dirname $0)
LOG_FILE=$BASE_DIR/photoframe.log
PID_FILE=$BASE_DIR/pidfile

# Load config (provides LOGGING, DELTA, PICTURE_DIR defaults)
[ -f "$BASE_DIR/config.sh" ] && . "$BASE_DIR/config.sh"

# Defaults if config.sh is missing or incomplete
[ -z "$LOGGING" ] && LOGGING=0
[ -z "$DELTA" ] && DELTA=86400
[ -z "$PICTURE_DIR" ] && PICTURE_DIR="/mnt/us/documents/pictures"

log()
{
	[ "$LOGGING" = "1" ] && echo "[$$] $(date): $1" >> $LOG_FILE
}

if [ -f $PID_FILE ]; then
  pid=$(cat $PID_FILE)
  if kill -0 $pid 2>/dev/null; then
    log "photoframe is already running pid=$pid"
    exit 1
  else
    log "starting photoframe base_dir=$BASE_DIR pid=$$"
    echo $$ > $PID_FILE
  fi
else
    log "starting photoframe base_dir=$BASE_DIR pid=$$"
  echo $$ > $PID_FILE
fi

changescreensaver()
{
	PICTURE_FILE="$PICTURE_DIR/$($BASE_DIR/random_file.sh "$PICTURE_DIR")"
	if [ -z "$PICTURE_FILE" ] || [ ! -f "$PICTURE_FILE" ]; then
		log "changescreensaver: invalid selection (picked='$PICTURE_FILE')"
		return 1
	fi
	log "changescreensaver $PICTURE_FILE"
	$BASE_DIR/show.sh "$PICTURE_FILE"
}

changescreensaver_with_backoff()
{
	# On PW3/5.x, blanket paints the stock screensaver after goingToScreenSaver.
	# We redraw multiple times with backoff to ensure our image is the last thing painted.
	(
		PICTURE_FILE="$PICTURE_DIR/$($BASE_DIR/random_file.sh "$PICTURE_DIR")"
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
					$BASE_DIR/show.sh "$PICTURE_FILE"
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
	) &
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

while true; do
	DELTA=$(get_delta)

	if [ "$IN_SCREENSAVER" = "1" ]; then
		# We're in screensaver mode - wait with timeout for rotation
		# No -m flag: wait for ONE event or timeout, then return
		log "waiting ${DELTA}s for next rotation (or event)"
		event=$(lipc-wait-event -s $DELTA com.lab126.powerd goingToScreenSaver,outOfScreenSaver 2>&1)
		exit_code=$?
	else
		# We're active - just wait for screensaver event (no timeout)
		log "waiting for screensaver event"
		event=$(lipc-wait-event com.lab126.powerd goingToScreenSaver,outOfScreenSaver 2>&1)
		exit_code=$?
	fi

	log "event='$event' exit=$exit_code"

	case "$event" in
		*goingToScreenSaver*)
			log "-> goingToScreenSaver"
			IN_SCREENSAVER=1
			changescreensaver_with_backoff
			;;
		*outOfScreenSaver*)
			log "-> outOfScreenSaver"
			IN_SCREENSAVER=0
			force_home
			;;
		*)
			# Timeout expired or unknown event - rotate if still in screensaver
			POWERD_STATE=`lipc-get-prop -s com.lab126.powerd state 2>/dev/null`
			# Treat screenSaver, readyToSuspend, suspended as "still sleeping"
			case "$POWERD_STATE" in
				screenSaver*|readyToSuspend*|suspend*)
					log "-> timeout rotation (state=$POWERD_STATE)"
					# Simple single draw - no backoff needed, blanket isn't racing us here
					changescreensaver
					;;
				*)
					log "-> not in screensaver (state=$POWERD_STATE)"
					IN_SCREENSAVER=0
					;;
			esac
			;;
	esac
done
