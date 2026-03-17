#!/bin/sh
BASE_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd -P)
PID_FILE=$BASE_DIR/pidfile

# Best-effort: clear any sleep inhibitors we may have set.
lipc-set-prop -i com.lab126.powerd preventAutoSuspend 0 2>/dev/null || true
lipc-set-prop -i com.lab126.powerd preventSuspend 0 2>/dev/null || true
lipc-set-prop -i com.lab126.powerd preventSleep 0 2>/dev/null || true

# Kill ALL photoframe.sh processes (handles orphaned instances)
KILLED=0
for pid in $(ps aux | grep '[p]hotoframe.sh' | awk '{print $2}'); do
  if kill $pid 2>/dev/null; then
    KILLED=$((KILLED + 1))
  fi
done

# Also kill any orphaned lipc listeners that photoframe may have left behind (pipeline child processes).
for pid in $(ps aux | grep '[l]ipc-wait-event -m com.lab126.powerd' | awk '{print $2}'); do
  kill $pid 2>/dev/null || true
done

# Clear RTC wakeup
for wakealarm in /sys/class/rtc/rtc*/wakealarm; do
  [ -e "$wakealarm" ] || continue
  echo 0 > "$wakealarm" 2>/dev/null || true
done

# Remove PID file
rm -f "$PID_FILE"

if [ $KILLED -eq 0 ]; then
  echo "Photoframe not running"
else
  echo "Photoframe stopped ($KILLED process(es))"
  echo "Stock screensaver will return on next sleep."
fi
