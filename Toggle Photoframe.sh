#!/bin/sh
# Name: Toggle Photoframe
# Author: Carlos
#
# Single Scriptlet to start/stop Photoframe depending on current state.
#

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd -P)
CONFIG_FILE="$SCRIPT_DIR/.photoframe-scriptlet.conf"
PHOTOFRAME_DIR=""

[ -f "$CONFIG_FILE" ] && . "$CONFIG_FILE"

if [ -n "$PHOTOFRAME_DIR" ] && [ -d "$PHOTOFRAME_DIR" ]; then
  BASE_DIR="$PHOTOFRAME_DIR"
elif [ -d "$SCRIPT_DIR/../photoframe" ]; then
  BASE_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/../photoframe" && pwd -P)
else
  BASE_DIR=/mnt/us/photoframe
fi
PID_FILE="$BASE_DIR/pidfile"

is_running() {
  # Prefer pidfile when present
  if [ -f "$PID_FILE" ]; then
    pid="$(cat "$PID_FILE" 2>/dev/null)"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      return 0
    fi
  fi

  # Fallback: any photoframe.sh process counts as running
  ps aux 2>/dev/null | grep -q '[p]hotoframe.sh'
}

if is_running; then
  echo "Photoframe: stopping..."
  "$BASE_DIR/stop.sh"
  # Return to Home booklet after running from a Scriptlet/KUAL.
  lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home 2>/dev/null || true
  echo "Photoframe: stopped."
else
  echo "Photoframe: starting..."
  "$BASE_DIR/start.sh"
  # Return to Home booklet so we don't get stuck on the Scriptlet UI.
  lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home 2>/dev/null || true
  echo "Photoframe: sleeping in 1s..."
  sleep 1
  # Put device to sleep so the photo shows immediately.
  lipc-send-event com.lab126.powerd.debug dbg_power_button_pressed 2>/dev/null \
    || lipc-set-prop com.lab126.powerd -i touchScreenSaverTimeout 1 2>/dev/null \
    || true
fi
