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

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd -P)"
REPO_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd -P)"

INPUT_DIR="${INPUT_DIR:-$REPO_ROOT/pictures-tmp}"
OUTPUT_DIR="${OUTPUT_DIR:-$REPO_ROOT/pictures}"

TARGET_W=1072
TARGET_H=1448

# Deterministic output ID length (hex chars). Set HASH_LEN=8 to reduce collision risk.
HASH_LEN="${HASH_LEN:-4}"

# Set DEBUG=1 to print basic decisions per image.
DEBUG="${DEBUG:-0}"

STYLE="${STYLE:-none}"       # none | ink | ink_wash | brush | litho | eink
BACKEND="${BACKEND:-auto}"   # auto | magick  (reserved for future: ffmpeg)

usage() {
  cat <<'USAGE'
Usage:
  tools/resize_pictures_for_pw3.sh [--style NAME] [--input-dir DIR] [--output-dir DIR]
                                  [--hash-len N] [--debug] [--list-styles]

Options:
  --style NAME       Optional style/effect to apply to all images (default: none)
  --list-styles      Print available styles and exit
  --input-dir DIR    Input directory (default: repo-root/pictures-tmp)
  --output-dir DIR   Output directory (default: repo-root/pictures)
  --hash-len N       Deterministic output ID length in hex chars (default: env HASH_LEN or 4)
  --debug            Print basic decisions per image (same as DEBUG=1)

Notes:
  - Styles are applied after resize to 1072x1448, so they are consistent for Kindle PW3.
  - Most styles require ImageMagick ('magick' or 'convert'). Install via:
      brew install imagemagick
USAGE
}

list_styles() {
  cat <<'STYLES'
Available styles:
  none         No extra processing (current behavior)
  ink          Pen-and-ink illustration (clean black lines on white, minimal tone)
  ink_wash     Ink + wash (strong edges + visible tonal depth/shading, watercolor-like)
  brush        Brush ink (soft, organic lines; sumi-e/charcoal feel; great for nature/portraits)
  litho        Lithograph / charcoal shading (gritty, velvety texture; great for faces/buildings)
  eink         E-ink friendly grayscale + gentle contrast + sharpening (safe default)
STYLES
}

sanitize_tag() {
  # Replace non-alnum with '_' to keep filenames safe.
  # shellcheck disable=SC2001
  echo "$1" | sed 's/[^A-Za-z0-9]/_/g'
}

have_magick() {
  command -v magick >/dev/null 2>&1 || command -v convert >/dev/null 2>&1
}

im_cmd() {
  # Print the ImageMagick command we should use ('magick' preferred, else 'convert').
  if command -v magick >/dev/null 2>&1; then
    echo "magick"
  else
    echo "convert"
  fi
}

require_magick_or_die() {
  if ! have_magick; then
    echo "error: style '$STYLE' requires ImageMagick ('magick' or 'convert')." >&2
    echo "hint: install with: brew install imagemagick" >&2
    exit 2
  fi
}

apply_style_inplace() {
  # Apply STYLE to the JPEG at path $1, in-place (writes via a temp file).
  f="$1"
  label="${2:-}"
  [ "$STYLE" = "none" ] && return 0

  # Keep IM operations deterministic & Kindle-friendly:
  # - strip metadata (we already handle EXIF separately, but this avoids extra chunks)
  # - work in grayscale
  # - write back as JPEG
  tmp_style="${f}.styled.jpg"

  case "$STYLE" in
    ink)
      # Pen-and-ink illustration via OpenCV. Tunable via env vars:
      #   INK_CANNY_LOW=60 INK_CANNY_HIGH=150 INK_KERNEL=3 INK_BLUR=5 INK_SOFTEN=3 INK_TONE=1
      command -v python3 >/dev/null 2>&1 || { echo "error: python3 not found (required for style 'ink')" >&2; exit 2; }
      python3 "$SCRIPT_DIR/line_ink.py" "$f" "$tmp_style" \
        --canny-low "${INK_CANNY_LOW:-60}" \
        --canny-high "${INK_CANNY_HIGH:-150}" \
        --kernel "${INK_KERNEL:-3}" \
        --blur "${INK_BLUR:-5}" \
        --soften "${INK_SOFTEN:-3}" \
        --tone "${INK_TONE:-1}" \
        --tone-min "${INK_TONE_MIN:-200}" \
        --tone-max "${INK_TONE_MAX:-255}" \
        --quality 90 ;;
    ink_wash)
      # Ink + wash: strong edges + visible tonal depth (like watercolor illustration).
      # Uses a much wider/darker tone range than 'ink' to show actual form/shading.
      # Env overrides: INK_TONE_MIN (default 120), INK_TONE_MAX (default 240).
      command -v python3 >/dev/null 2>&1 || { echo "error: python3 not found (required for style 'ink_wash')" >&2; exit 2; }
      python3 "$SCRIPT_DIR/line_ink.py" "$f" "$tmp_style" \
        --canny-low "${INK_CANNY_LOW:-60}" \
        --canny-high "${INK_CANNY_HIGH:-150}" \
        --kernel "${INK_KERNEL:-3}" \
        --blur "${INK_BLUR:-5}" \
        --soften "${INK_SOFTEN:-3}" \
        --tone "${INK_TONE:-1}" \
        --tone-min "${INK_TONE_MIN:-120}" \
        --tone-max "${INK_TONE_MAX:-240}" \
        --quality 90 ;;
    brush)
      # Brush ink: soft, organic lines (sumi-e / charcoal feel).
      # Uses elliptical kernel for more natural dilation + softer Canny + stronger final blur.
      # Great for nature, animals, portraits. Env overrides work (BRUSH_* prefix).
      command -v python3 >/dev/null 2>&1 || { echo "error: python3 not found (required for style 'brush')" >&2; exit 2; }
      python3 "$SCRIPT_DIR/line_ink.py" "$f" "$tmp_style" \
        --canny-low "${BRUSH_CANNY_LOW:-70}" \
        --canny-high "${BRUSH_CANNY_HIGH:-140}" \
        --kernel "${BRUSH_KERNEL:-3}" \
        --kernel-shape ellipse \
        --blur "${BRUSH_BLUR:-5}" \
        --soften "${BRUSH_SOFTEN:-5}" \
        --tone "${BRUSH_TONE:-1}" \
        --tone-min "${BRUSH_TONE_MIN:-180}" \
        --tone-max "${BRUSH_TONE_MAX:-255}" \
        --quality 90 ;;
    litho)
      # Lithograph / charcoal shading: gritty, velvety texture with strong edges.
      # Uses bilateral filter (edge-preserving smoothing) + CLAHE (local contrast) + subtle grain.
      # Great for faces, buildings, nature. Env overrides: LITHO_* prefix.
      command -v python3 >/dev/null 2>&1 || { echo "error: python3 not found (required for style 'litho')" >&2; exit 2; }
      python3 "$SCRIPT_DIR/lithograph.py" "$f" "$tmp_style" \
        --bilateral-d "${LITHO_BILATERAL_D:-9}" \
        --bilateral-sigma "${LITHO_BILATERAL_SIGMA:-75}" \
        --clahe-limit "${LITHO_CLAHE_LIMIT:-3.0}" \
        --clahe-grid "${LITHO_CLAHE_GRID:-8}" \
        --grain "${LITHO_GRAIN:-6}" \
        --quality 90 ;;
    eink)
      require_magick_or_die
      IM="$(im_cmd)"
      # E-ink tends to “fill in” shadows; bias slightly brighter while keeping crisp edges.
      # Goal: readable midtones on Kindle without crushing highlights.
      "$IM" "$f" -strip -colorspace Gray \
        -contrast-stretch 0.25%x0.25% \
        -brightness-contrast 8x12 \
        -unsharp 0x0.7 \
        -quality 90 "$tmp_style" ;;
    *)
      echo "error: unknown style '$STYLE' (run --list-styles)" >&2
      exit 2 ;;
  esac

  mv -f "$tmp_style" "$f"
}

sips_inplace() {
  # Run a sips operation in-place safely by writing to a temp output then moving over the input.
  # This avoids cases where `sips ... --out "$same_path"` returns a non-zero exit code.
  in="$1"; shift
  out="${in}.sips_out.jpg"
  rm -f "$out"
  if sips "$@" "$in" --out "$out" >/dev/null 2>&1; then
    mv -f "$out" "$in"
    return 0
  fi
  rm -f "$out" >/dev/null 2>&1 || true
  return 1
}

while [ $# -gt 0 ]; do
  case "$1" in
    --style)
      [ $# -ge 2 ] || { echo "error: --style requires a value" >&2; exit 2; }
      STYLE="$2"; shift 2 ;;
    --list-styles)
      list_styles; exit 0 ;;
    --input-dir)
      [ $# -ge 2 ] || { echo "error: --input-dir requires a value" >&2; exit 2; }
      INPUT_DIR="$2"; shift 2 ;;
    --output-dir)
      [ $# -ge 2 ] || { echo "error: --output-dir requires a value" >&2; exit 2; }
      OUTPUT_DIR="$2"; shift 2 ;;
    --hash-len)
      [ $# -ge 2 ] || { echo "error: --hash-len requires a value" >&2; exit 2; }
      HASH_LEN="$2"; shift 2 ;;
    --debug)
      DEBUG=1; shift 1 ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      echo "error: unknown argument: $1" >&2
      usage >&2
      exit 2 ;;
  esac
done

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
  # Derive a deterministic ID from the input file content + target dims + style.
  in="$1"
  base_hash="$(hash_file_hex "$in")"
  if command -v shasum >/dev/null 2>&1; then
    full_hash="$(printf '%s' "${base_hash}_${TARGET_W}x${TARGET_H}_${STYLE}" | shasum -a 256 | awk '{print $1}')"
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

# Build a stable file list first so we can show progress (and avoid subshell issues with pipelines).
FILELIST0="$TMP_DIR/filelist0"
find "$INPUT_DIR" -maxdepth 1 -type f \( \
  -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.heic' -o -iname '*.heif' \
  \) -print0 >"$FILELIST0"

# Count files (null-delimited).
TOTAL=0
if command -v python3 >/dev/null 2>&1; then
  TOTAL="$(python3 - "$FILELIST0" <<'PY' 2>/dev/null || echo 0
from pathlib import Path
data = Path(__import__("sys").argv[1]).read_bytes()
print(data.count(b"\x00"))
PY
)"
else
  # Fallback: rough count (may be wrong if filenames contain newlines; acceptable for progress only).
  TOTAL="$(find "$INPUT_DIR" -maxdepth 1 -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.heic' -o -iname '*.heif' \) | wc -l | tr -d ' ')"
fi

echo "Processing $TOTAL image(s) from: $INPUT_DIR"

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

# Best-effort orientation for non-JPEG inputs (e.g., HEIC) via sips.
# Returns 1..8, or 1 if unknown.
get_sips_orientation() {
  in="$1"
  o="$(sips -g orientation "$in" 2>/dev/null | awk '/orientation/{print $2}')"
  case "$o" in
    1|2|3|4|5|6|7|8) echo "$o" ;;
    *) echo 1 ;;
  esac
}

get_jpeg_dims() {
  # Print "w h" for a JPEG by parsing the SOF marker (no external deps).
  f="$1"
  command -v python3 >/dev/null 2>&1 || { echo ""; return; }
  python3 - "$f" <<'PY' 2>/dev/null || true
import sys
from pathlib import Path

data = Path(sys.argv[1]).read_bytes()
if not data.startswith(b"\xff\xd8"):
    raise SystemExit(0)

i = 2
n = len(data)
while i + 4 <= n:
    # scan to marker
    if data[i] != 0xFF:
        i += 1
        continue
    while i < n and data[i] == 0xFF:
        i += 1
    if i >= n:
        break
    marker = data[i]
    i += 1
    # Standalone markers
    if marker in (0xD8, 0xD9) or (0xD0 <= marker <= 0xD7):
        continue
    if i + 2 > n:
        break
    seglen = int.from_bytes(data[i:i+2], "big")
    segstart = i + 2
    segend = i + seglen
    if segend > n:
        break
    # SOF markers define frame size (exclude DHT/DAC etc.)
    if marker in (0xC0,0xC1,0xC2,0xC3,0xC5,0xC6,0xC7,0xC9,0xCA,0xCB,0xCD,0xCE,0xCF):
        if segstart + 7 <= segend:
            h = int.from_bytes(data[segstart+1:segstart+3], "big")
            w = int.from_bytes(data[segstart+3:segstart+5], "big")
            print(f"{w} {h}")
            raise SystemExit(0)
    i = segend
PY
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

while IFS= read -r -d '' in_path; do
  base="$(basename "$in_path")"
  # Process everything in pictures-tmp (including filenames that look like outputs).

  count_in=$((count_in + 1))
  stem="${base%.*}"

  # Deterministic output name: same input bytes => same output filename.
  # Note: with HASH_LEN=4 collisions are possible (1/65536); set HASH_LEN=8 if needed.
  id="$(deterministic_id "$in_path")"
  style_tag="$(sanitize_tag "$STYLE")"
  if [ "$STYLE" = "none" ]; then
    out_path="$OUTPUT_DIR/img_processed_${id}.jpg"
  else
    out_path="$OUTPUT_DIR/img_processed_${style_tag}_${id}.jpg"
  fi

  # Work file (use deterministic id to avoid collisions for repeated stems like IMG_0001.*)
  tmp="$TMP_DIR/img_${id}.jpg"

  # Convert to JPEG (strips some metadata, normalizes format)
  if ! sips -s format jpeg -s formatOptions 90 "$in_path" --out "$tmp" >/dev/null 2>&1; then
    [ "$DEBUG" -eq 1 ] && echo "[$base] convert failed, skipping" >&2
    continue
  fi

  # Normalize EXIF orientation (rotate pixels if needed, then reset orientation tag).
  # This avoids "sideways" display on devices that ignore EXIF orientation.
  # Important: HEIC->JPEG conversion via `sips` preserves EXIF Orientation even when
  # `sips -g orientation` on the HEIC itself returns `<nil>`, so we always read it from `$tmp`.
  orient="$(get_exif_orientation "$tmp")"
  case "$orient" in
    ""|"<nil>"|0|1) : ;;
    2) sips_inplace "$tmp" -f horizontal || true ;;
    3) sips_inplace "$tmp" -r 180 || true ;;
    4) sips_inplace "$tmp" -f vertical || true ;;
    5) sips_inplace "$tmp" -f horizontal || true; sips_inplace "$tmp" -r 270 || true ;;
    6) sips_inplace "$tmp" -r 90 || true ;;
    7) sips_inplace "$tmp" -f horizontal || true; sips_inplace "$tmp" -r 90 || true ;;
    8) sips_inplace "$tmp" -r 270 || true ;;
    *) : ;;
  esac

  # IMPORTANT: Strip EXIF now (especially Orientation).
  # Some tools (including macOS Preview) may display based on EXIF orientation even
  # when the underlying pixels are still rotated. Kindle ignores EXIF orientation,
  # so we want pixel geometry to be the single source of truth throughout.
  strip_exif_inplace "$tmp"

  # Get dimensions.
  # Prefer `sips -g` (fast, works for most files). If it returns "<nil>", fall back to parsing JPEG SOF.
  w="$(sips -g pixelWidth "$tmp" 2>/dev/null | awk '/pixelWidth/{print $2}')"
  h="$(sips -g pixelHeight "$tmp" 2>/dev/null | awk '/pixelHeight/{print $2}')"
  case "$w" in ""|"<nil>"|*[!0-9]*) w="" ;; esac
  case "$h" in ""|"<nil>"|*[!0-9]*) h="" ;; esac
  if [ -z "$w" ] || [ -z "$h" ]; then
    dims="$(get_jpeg_dims "$tmp")"
    w="${dims% *}"
    h="${dims#* }"
  fi

  # sips can sometimes return "<nil>" on failure; ensure we have integers before doing math.
  case "$w" in
    ""|"<nil>"|*[!0-9]*) [ "$DEBUG" -eq 1 ] && echo "[$base] invalid width '$w', skipping" >&2; continue ;;
  esac
  case "$h" in
    ""|"<nil>"|*[!0-9]*) [ "$DEBUG" -eq 1 ] && echo "[$base] invalid height '$h', skipping" >&2; continue ;;
  esac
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
  case "$final_w" in ""|"<nil>"|*[!0-9]*) final_w="" ;; esac
  case "$final_h" in ""|"<nil>"|*[!0-9]*) final_h="" ;; esac
  if [ -z "$final_w" ] || [ -z "$final_h" ]; then
    dims="$(get_jpeg_dims "$tmp")"
    final_w="${dims% *}"
    final_h="${dims#* }"
  fi
  if [ "$final_w" = "$TARGET_H" ] && [ "$final_h" = "$TARGET_W" ]; then
    [ "$DEBUG" -eq 1 ] && echo "[$base] swapped dims detected (${final_w}x${final_h}), rotating+resampling" >&2
    sips -r 90 "$tmp" --out "$tmp" >/dev/null 2>&1
    sips -z "$TARGET_H" "$TARGET_W" "$tmp" --out "$tmp" >/dev/null 2>&1
  fi

  # Optional style/effect (applied after sizing so results are consistent).
  apply_style_inplace "$tmp" "$stem"

  # Strip EXIF so viewers/devices don't apply orientation a second time.
  # (Some tooling/devices can get confused if an EXIF orientation tag survives.)
  strip_exif_inplace "$tmp"

  # Final output
  cp "$tmp" "$out_path"
  count_out=$((count_out + 1))

  # Progress output (always on, lightweight).
  if [ "$TOTAL" -gt 0 ] 2>/dev/null; then
    pct=$(( (count_in * 100) / TOTAL ))
  else
    pct=0
  fi
  echo "[$count_in/$TOTAL] (${pct}%) $base -> $(basename "$out_path")"

done <"$FILELIST0"

echo "Done. Wrote $count_out file(s) to: $OUTPUT_DIR"
