#!/bin/sh

BASE_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd -P)

# Logging is controlled by config.sh only.
[ -f "$BASE_DIR/config.sh" ] && . "$BASE_DIR/config.sh"
[ -z "$LOGGING" ] && LOGGING=0

if [ "$LOGGING" = "1" ]; then
  LOG_FILE="$BASE_DIR/fbink.log"
else
  LOG_FILE=/dev/null
fi

/usr/local/bin/fbink -i "$1" -g h=-2,w=-2,halign=CENTER,valign=CENTER -B WHITE -c -f >"$LOG_FILE" 2>&1

batt=$(lipc-get-prop com.lab126.powerd battLevel)
if [ $batt -lt 10 ]; then
  /usr/local/bin/fbink -x -1 -y -1 $batt >"$LOG_FILE" 2>&1
fi
