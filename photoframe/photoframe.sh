#!/bin/sh

BASE_DIR=$(dirname $0)
LOG_FILE=$BASE_DIR/photoframe.log
DELTA_FILE=$BASE_DIR/delta.txt
PICTURE_DIR="/mnt/us/documents/pictures"
PID_FILE=$BASE_DIR/pidfile

log()
{
	[ ! -e $BASE_DIR/NO_LOGGING ] &&  echo "[$$] $(date): $1" >> $LOG_FILE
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

		draw_if_screensaver()
		{
			st=$(lipc-get-prop -s com.lab126.powerd state)
			if [ "$st" != "screenSaver" ]; then
				log "skip draw (state=$st)"
				return 1
			fi
			$BASE_DIR/show.sh "$PICTURE_FILE"
			return 0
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

setwakeup()
{
	DELTA=$(cat $DELTA_FILE)
	lipc-set-prop -i com.lab126.powerd rtcWakeup $DELTA
	log "setwakeup $DELTA"
}

# Event names & ordering vary across Kindle models/firmware.
# We only log the high-signal events we actually act on.
lipc-wait-event -m com.lab126.powerd "*" | while IFS= read -r event; do
	case "$event" in
		goingToScreenSaver*)
			log "event=goingToScreenSaver"
			changescreensaver_with_backoff;;
		# On PW3, these fire when the user wakes the device (leaving screensaver).
		outOfScreenSaver*|exitingScreenSaver*)
			log "event=leaving_screensaver"
			force_home;;
		# Different firmwares use different suspend event names.
		readyToSuspend*|suspending*|goingToSuspend*)
			log "event=readyToSuspend"
			setwakeup;;
	esac
done;
