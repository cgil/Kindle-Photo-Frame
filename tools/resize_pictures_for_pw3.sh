#!/bin/sh
#
# Resize/crop local images for Kindle Paperwhite 3.
#
# Workflow:
# - Put originals in ./pictures-tmp/
# - Run this script
# - Processed JPEGs go to ./pictures/ (ready to scp to Kindle)
#
# Strategy: Center-crop to portrait aspect ratio, then resize to 1072×1448.
# Note on orientation:
# - Some cameras/phones store images "sideways" with an EXIF orientation tag.
# - Kindle (and some other viewers) may ignore EXIF orientation and display the raw pixels.
# - So we normalize orientation (rotate pixels + reset orientation tag) before cropping/resizing.
#

set -eu

INPUT_DIR="pictures-tmp"
OUTPUT_DIR="pictures"

TARGET_W=1072
TARGET_H=1448

# Deterministic output ID length (hex chars). Set HASH_LEN=8 to reduce collision risk.
HASH_LEN="${HASH_LEN:-4}"

# Set DEBUG=1 to print basic decisions per image.
DEBUG="${DEBUG:-0}"

if ! command -v sips >/dev/null 2>&1; then
  echo "error: 'sips' not found (macOS only)." >&2
  exit 2
fi

[ -x "$(command -v python3)" ] || {
  # We use python3 to read EXIF Orientation reliably. `sips -g orientation` is not
  # dependable for some iPhone photos (can report <nil> even when EXIF has a value).
  echo "warning: python3 not found; EXIF orientation normalization may be unreliable." >&2
}

[ -d "$INPUT_DIR" ] || { echo "error: $INPUT_DIR not found" >&2; exit 2; }

mkdir -p "$OUTPUT_DIR"

hash_file_hex() {
  # Print a stable hex digest for a file's contents.
  # Prefer SHA-256; fall back to md5 if needed.
  f="$1"
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$f" | awk '{print $1}'
  elif command -v md5 >/dev/null 2>&1; then
    # macOS md5 outputs only the hash when using -q
    md5 -q "$f"
  elif command -v openssl >/dev/null 2>&1; then
    openssl dgst -sha256 "$f" | awk '{print $2}'
  else
    echo "error: need one of shasum/md5/openssl for deterministic naming" >&2
    exit 2
  fi
}

deterministic_id() {
  # Derive a deterministic ID from the input file content + target dims.
  in="$1"
  base_hash="$(hash_file_hex "$in")"
  if command -v shasum >/dev/null 2>&1; then
    full_hash="$(printf '%s' "${base_hash}_${TARGET_W}x${TARGET_H}" | shasum -a 256 | awk '{print $1}')"
  else
    full_hash="$base_hash"
  fi
  printf '%s' "$full_hash" | cut -c1-"$HASH_LEN"
}

TMP_DIR="$OUTPUT_DIR/.tmp_resize"
rm -rf "$TMP_DIR"
mkdir -p "$TMP_DIR"
trap 'rm -rf "$TMP_DIR"' EXIT

count_in=0
count_out=0

# Read EXIF orientation from a JPEG using python3 (returns 1..8, or 1 if missing/unknown).
get_exif_orientation() {
  in="$1"
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$in" <<'PY' 2>/dev/null || echo 1
import struct, sys
from pathlib import Path

def exif_orientation(path: Path):
    data = path.read_bytes()
    if not data.startswith(b"\xff\xd8"):
        return 1
    i = 2
    while i + 4 <= len(data):
        if data[i] != 0xFF:
            i += 1
            continue
        marker = data[i+1]
        i += 2
        if marker in (0xD9, 0xDA):  # EOI / SOS
            break
        if i + 2 > len(data):
            break
        seg_len = struct.unpack('>H', data[i:i+2])[0]
        seg_start = i + 2
        seg_end = i + seg_len
        if seg_end > len(data):
            break
        if marker == 0xE1 and data[seg_start:seg_start+6] == b'Exif\x00\x00':
            exif = data[seg_start+6:seg_end]
            if len(exif) < 8:
                return 1
            endian = exif[:2]
            if endian == b'II':
                le = True
            elif endian == b'MM':
                le = False
            else:
                return 1
            u16 = (lambda b: struct.unpack('<H' if le else '>H', b)[0])
            u32 = (lambda b: struct.unpack('<I' if le else '>I', b)[0])
            if u16(exif[2:4]) != 0x2A:
                return 1
            ifd0_off = u32(exif[4:8])
            if ifd0_off + 2 > len(exif):
                return 1
            n = u16(exif[ifd0_off:ifd0_off+2])
            base = ifd0_off + 2
            for idx in range(n):
                ent = base + 12*idx
                if ent + 12 > len(exif):
                    break
                tag = u16(exif[ent:ent+2])
                typ = u16(exif[ent+2:ent+4])
                cnt = u32(exif[ent+4:ent+8])
                val = exif[ent+8:ent+12]
                if tag == 0x0112:  # Orientation
                    if typ == 3 and cnt >= 1:
                        return u16(val[:2])
                    return u16(val[:2])
            return 1
        i = seg_end
    return 1

try:
    o = exif_orientation(Path(sys.argv[1]))
    if o not in (1,2,3,4,5,6,7,8):
        o = 1
    print(o)
except Exception:
    print(1)
PY
  else
    echo 1
  fi
}

# Strip EXIF APP1 segment(s) from a JPEG in-place.
# We do this because Kindle ignores EXIF orientation and some macOS tooling will
# display/measure based on EXIF orientation, which can be confusing once we've
# already rotated the pixels.
strip_exif_inplace() {
  f="$1"
  command -v python3 >/dev/null 2>&1 || return 0
  python3 - "$f" <<'PY' 2>/dev/null || true
import os, struct, sys, tempfile

path = sys.argv[1]
with open(path, "rb") as fp:
    data = fp.read()

if not data.startswith(b"\xff\xd8"):
    raise SystemExit(0)

out = bytearray(b"\xff\xd8")
i = 2
n = len(data)

while i + 1 < n:
    if data[i] != 0xFF:
        out.extend(data[i:])
        break

    # Skip fill bytes (0xFF...)
    j = i
    while j < n and data[j] == 0xFF:
        j += 1
    if j >= n:
        break

    marker = data[j]
    i = j + 1

    # Start of Scan / End of Image: copy remainder and stop
    if marker in (0xDA, 0xD9):
        out.extend(b"\xff" + bytes([marker]))
        out.extend(data[i:])
        break

    if i + 2 > n:
        break
    seglen = struct.unpack(">H", data[i:i+2])[0]
    seg_start = i + 2
    seg_end = i + seglen
    if seg_end > n:
        break

    seg_payload = data[seg_start:seg_end]

    # Drop EXIF APP1 segments.
    if marker == 0xE1 and seg_payload.startswith(b"Exif\x00\x00"):
        i = seg_end
        continue

    out.extend(b"\xff" + bytes([marker]))
    out.extend(data[i:seg_end])
    i = seg_end

fd, tmp = tempfile.mkstemp(prefix="strip_exif_", suffix=".jpg", dir=os.path.dirname(path) or None)
try:
    with os.fdopen(fd, "wb") as fp:
        fp.write(out)
    os.replace(tmp, path)
finally:
    try:
        os.unlink(tmp)
    except OSError:
        pass
PY
}

find "$INPUT_DIR" -maxdepth 1 -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \) -print0 | \
while IFS= read -r -d '' in_path; do
  base="$(basename "$in_path")"
  case "$base" in img_processed_*) continue ;; esac

  count_in=$((count_in + 1))
  stem="${base%.*}"

  # Deterministic output name: same input bytes => same output filename.
  # Note: with HASH_LEN=4 collisions are possible (1/65536); set HASH_LEN=8 if needed.
  id="$(deterministic_id "$in_path")"
  out_path="$OUTPUT_DIR/img_processed_${id}.jpg"

  # Work file
  tmp="$TMP_DIR/$stem.jpg"

  # Determine EXIF orientation from the original *before* conversion (conversion can drop tags).
  # For non-JPEGs or missing EXIF, this returns 1.
  exif_orient="$(get_exif_orientation "$in_path")"

  # Convert to JPEG (strips some metadata, normalizes format)
  sips -s format jpeg -s formatOptions 90 "$in_path" --out "$tmp" >/dev/null 2>&1

  # Normalize EXIF orientation (rotate pixels if needed, then reset orientation tag).
  # This avoids "sideways" display on devices that ignore EXIF orientation.
  orient="$exif_orient"
  case "$orient" in
    ""|"<nil>"|0|1) : ;;
    2) sips -f horizontal "$tmp" --out "$tmp" >/dev/null 2>&1 ;;
    3) sips -r 180 "$tmp" --out "$tmp" >/dev/null 2>&1 ;;
    4) sips -f vertical "$tmp" --out "$tmp" >/dev/null 2>&1 ;;
    5) sips -f horizontal "$tmp" --out "$tmp" >/dev/null 2>&1; sips -r 270 "$tmp" --out "$tmp" >/dev/null 2>&1 ;;
    6) sips -r 90 "$tmp" --out "$tmp" >/dev/null 2>&1 ;;
    7) sips -f horizontal "$tmp" --out "$tmp" >/dev/null 2>&1; sips -r 90 "$tmp" --out "$tmp" >/dev/null 2>&1 ;;
    8) sips -r 270 "$tmp" --out "$tmp" >/dev/null 2>&1 ;;
    *) : ;;
  esac

  # Get dimensions
  w="$(sips -g pixelWidth "$tmp" 2>/dev/null | awk '/pixelWidth/{print $2}')"
  h="$(sips -g pixelHeight "$tmp" 2>/dev/null | awk '/pixelHeight/{print $2}')"

  [ -z "$w" ] || [ -z "$h" ] && continue
  [ "$DEBUG" -eq 1 ] && echo "[$base] after-orient: w=$w h=$h orient=$orient" >&2

  # Calculate crop to portrait aspect ratio (TARGET_W/TARGET_H = 1072/1448 ≈ 0.74)
  # We want to crop to this aspect ratio, then resize
  target_ratio_w=$TARGET_W
  target_ratio_h=$TARGET_H

  # Calculate what dimensions we'd have if we crop to target aspect
  # If current ratio is wider than target, crop width; if taller, crop height
  # current_ratio = w/h, target_ratio = 1072/1448
  # Compare: w * 1448 vs h * 1072

  if [ $((w * target_ratio_h)) -gt $((h * target_ratio_w)) ]; then
    # Image is wider than target ratio - crop width (left/right)
    new_w=$((h * target_ratio_w / target_ratio_h))
    new_h=$h
  else
    # Image is taller than target ratio - crop height (top/bottom)
    new_w=$w
    new_h=$((w * target_ratio_h / target_ratio_w))
  fi

  # Center crop to new dimensions, then resize to target
  sips -c "$new_h" "$new_w" "$tmp" --out "$tmp" >/dev/null 2>&1
  sips -z "$TARGET_H" "$TARGET_W" "$tmp" --out "$tmp" >/dev/null 2>&1

  # Sanity check: ensure final pixels are exactly TARGET_W x TARGET_H.
  # If they are swapped, rotate and resample again.
  final_w="$(sips -g pixelWidth "$tmp" 2>/dev/null | awk '/pixelWidth/{print $2}')"
  final_h="$(sips -g pixelHeight "$tmp" 2>/dev/null | awk '/pixelHeight/{print $2}')"
  if [ "$final_w" = "$TARGET_H" ] && [ "$final_h" = "$TARGET_W" ]; then
    [ "$DEBUG" -eq 1 ] && echo "[$base] swapped dims detected (${final_w}x${final_h}), rotating+resampling" >&2
    sips -r 90 "$tmp" --out "$tmp" >/dev/null 2>&1
    sips -z "$TARGET_H" "$TARGET_W" "$tmp" --out "$tmp" >/dev/null 2>&1
  fi

  # Strip EXIF so viewers/devices don't apply orientation a second time.
  strip_exif_inplace "$tmp"

  # Final output
  cp "$tmp" "$out_path"
  count_out=$((count_out + 1))

done

echo "Done. Processed files in: $OUTPUT_DIR"
