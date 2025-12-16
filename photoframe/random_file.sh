#!/bin/sh

DIR=$1

# Only consider image files (ignore directories, other files)
list=""
count=0
for f in "$DIR"/*; do
  [ -f "$f" ] || continue
  case "$f" in
    *.jpg|*.jpeg|*.png|*.JPG|*.JPEG|*.PNG)
      count=$((count + 1))
      list="${list}${f##*/}
"
      ;;
  esac
done

[ "$count" -lt 1 ] && exit 1

# Better randomness: use /dev/urandom if available, else mix more entropy
if [ -r /dev/urandom ]; then
  RND=$(od -An -N2 -tu2 /dev/urandom 2>/dev/null | tr -d ' ')
else
  # Fallback: mix PID, time, and nanoseconds if available
  RND=$(( $$ * $(date +%s) + ${RANDOM:-$$} ))
fi

N=$(( (RND % count) + 1 ))

# Print the Nth filename
printf "%s" "$list" | sed -n "${N}p"
