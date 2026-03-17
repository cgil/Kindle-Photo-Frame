#!/bin/sh
BASE_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd -P)
PID_FILE=$BASE_DIR/pidfile

if [ -f $PID_FILE ]; then
  pid=$(cat $PID_FILE)
  if kill -0 $pid 2>/dev/null; then
    # Already running
    echo "Photoframe already running (PID: $pid)"
    exit 1
  fi
fi

echo "Photoframe starting..."

# Start photoframe in background
cd "$BASE_DIR"
# IMPORTANT: When launched from a Scriptlet/KUAL, stdout/stderr may be displayed on-screen.
# Redirect all output so random lipc/powerd errors don't get painted over the screensaver image.
./photoframe.sh >> "$BASE_DIR/photoframe.daemon.log" 2>&1 &

echo "Starting in background."
echo "Press the power button to sleep and show a photo."

# Optional auto-sleep: create /mnt/us/photoframe/AUTO_SLEEP to enable.
if [ -e "$BASE_DIR/AUTO_SLEEP" ]; then
  echo "AUTO_SLEEP enabled: sleeping in 1s..."
  sleep 1
  # Simulate a normal power button press.
  lipc-send-event com.lab126.powerd.debug dbg_power_button_pressed 2>/dev/null || true
fi
