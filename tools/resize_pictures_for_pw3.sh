#!/bin/sh
#
# Resize/crop local images to Kindle Paperwhite 3 native resolution to speed up FBInk rendering.
#
# Output: writes JPEGs to an output directory.
# Optionally archives (moves) originals after successful conversion (staging workflow).
#
# Usage:
#   # Staging workflow (recommended):
#   #   - put originals in ./pictures-tmp/
#   #   - resized JPEGs go to ./pictures/
#   #   - originals are moved to ./pictures-tmp/_processed/<timestamp>/
#   ./tools/resize_pictures_for_pw3.sh --staging
#
#   # Explicit paths (non-destructive: does NOT move originals)
#   ./tools/resize_pictures_for_pw3.sh /path/to/input_pictures /path/to/output_dir
#
# Notes:
# - Target resolution: 1072x1448 (PW3 portrait, 300dpi).
# - Strategy: "cover" center-crop to exact size (fills screen; may crop edges).
#

set -eu

MODE="${1:-}"
INPUT_DIR="${1:-pictures}"
OUTPUT_DIR="${2:-pictures_pw3}"
ARCHIVE_DIR=""

if [ "$MODE" = "--staging" ]; then
  INPUT_DIR="pictures-tmp"
  OUTPUT_DIR="pictures"
  ts="$(date +%Y%m%d-%H%M%S)"
  ARCHIVE_DIR="$INPUT_DIR/_processed/$ts"
fi

TARGET_W=1072
TARGET_H=1448

if ! command -v sips >/dev/null 2>&1; then
  echo "error: 'sips' not found (this script is meant to run on macOS)." >&2
  exit 2
fi

if [ ! -d "$INPUT_DIR" ]; then
  echo "error: input dir not found: $INPUT_DIR" >&2
  exit 2
fi

mkdir -p "$OUTPUT_DIR"
if [ -n "$ARCHIVE_DIR" ]; then
  mkdir -p "$ARCHIVE_DIR"
fi

# Use a temp directory inside the output folder (workspace-safe in sandboxed environments).
TMP_DIR="$OUTPUT_DIR/.tmp_pw3_resize"
rm -rf "$TMP_DIR"
mkdir -p "$TMP_DIR"
trap 'rm -rf "$TMP_DIR"' EXIT

count_in=0
count_out=0

for in_path in "$INPUT_DIR"/*; do
  [ -f "$in_path" ] || continue
  case "$in_path" in
    *.jpg|*.jpeg|*.png|*.JPG|*.JPEG|*.PNG) ;;
    *) continue ;;
  esac

  count_in=$((count_in + 1))

  base="$(basename "$in_path")"
  stem="${base%.*}"
  out_path="$OUTPUT_DIR/$stem.jpg"
  tmp_scaled="$TMP_DIR/$stem.scaled.jpg"

  # Read dimensions
  w="$(sips -g pixelWidth "$in_path" 2>/dev/null | awk '/pixelWidth/ {print $2}')"
  h="$(sips -g pixelHeight "$in_path" 2>/dev/null | awk '/pixelHeight/ {print $2}')"
  if [ -z "$w" ] || [ -z "$h" ]; then
    echo "skip (could not read dimensions): $in_path" >&2
    continue
  fi

  # Decide whether to scale by height or width for a cover-crop:
  # Compare (w/h) to (TARGET_W/TARGET_H) without floats: w*TARGET_H ? h*TARGET_W
  if [ $((w * TARGET_H)) -gt $((h * TARGET_W)) ]; then
    # Source is wider than target -> scale by height
    sips --resampleHeight "$TARGET_H" "$in_path" --out "$tmp_scaled" >/dev/null
  else
    # Source is taller/narrower -> scale by width
    sips --resampleWidth "$TARGET_W" "$in_path" --out "$tmp_scaled" >/dev/null
  fi

  # Center-crop to exact target size and encode as JPEG
  sips -c "$TARGET_H" "$TARGET_W" \
    -s format jpeg -s formatOptions 85 \
    "$tmp_scaled" --out "$out_path" >/dev/null

  count_out=$((count_out + 1))

  # In staging mode, archive the original only after we've successfully written output.
  if [ -n "$ARCHIVE_DIR" ]; then
    mv "$in_path" "$ARCHIVE_DIR/$base"
  fi
done

echo "PW3 resize complete."
echo "  input:  $INPUT_DIR"
echo "  output: $OUTPUT_DIR"
echo "  target: ${TARGET_W}x${TARGET_H}"
echo "  files:  $count_out/$count_in"
if [ -n "$ARCHIVE_DIR" ]; then
  echo "  archived originals: $ARCHIVE_DIR"
fi
