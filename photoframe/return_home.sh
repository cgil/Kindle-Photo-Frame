#!/bin/sh
#
# Best-effort attempt to force the Kindle UI back to Home.
# Use this when you wake up to a "blank white screen with only the status bar".
#

echo "Attempting to return to Home..."

# 1) Start Home booklet via appmgrd (common KUAL technique on 5.x).
lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home 2>/dev/null && {
  echo "Sent appmgrd start home."
  exit 0
}

# 2) Fallback: try sending an event (some firmwares accept this).
lipc-send-event com.lab126.appmgrd start app://com.lab126.booklet.home 2>/dev/null && {
  echo "Sent appmgrd event start home."
  exit 0
}

echo "Could not start Home via appmgrd (command may not be supported on this firmware)."
echo "Workaround: open Quick Settings, tap 'Home' if present, or reboot framework."
exit 1
