#!/bin/bash
#
# Sync processed images from this repo to a Kindle over SSH.
#
# Why:
# - `scp -r pictures/ ...` will copy new files but won't delete removed ones.
# - This script makes the Kindle pictures folder match your local processed set.
#
# Safety:
# - By default, only manages files matching img_processed_*.jpg.
# - It will NOT touch other files in the remote pictures folder.
#
set -euo pipefail

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd -P)"

HOST="${KINDLE_HOST:-kindle}"
USER="${KINDLE_USER:-root}"
USERSTORE="${KINDLE_USERSTORE:-/mnt/us}"
DOCUMENTS_DIR="${KINDLE_DOCUMENTS_DIR:-$USERSTORE/documents}"
LOCAL_DIR="${KINDLE_LOCAL_PICTURES_DIR:-$REPO_ROOT/pictures}"
REMOTE_DIR="${KINDLE_PICTURES_DIR:-$DOCUMENTS_DIR/pictures}"
PATTERN="img_processed_*.jpg"
DRY_RUN=0

usage() {
  cat <<'USAGE'
Usage:
  tools/sync_pictures_to_kindle.sh [--host HOST] [--user USER]
                                  [--local-dir DIR] [--remote-dir DIR]
                                  [--pattern GLOB] [--dry-run]

Defaults:
  --host kindle
  --user root
  --local-dir repo-root/pictures
  --remote-dir /mnt/us/documents/pictures
  --pattern 'img_processed_*.jpg'

Environment overrides:
  KINDLE_HOST, KINDLE_USER, KINDLE_USERSTORE, KINDLE_DOCUMENTS_DIR,
  KINDLE_PICTURES_DIR, KINDLE_LOCAL_PICTURES_DIR

Examples:
  tools/sync_pictures_to_kindle.sh
  tools/sync_pictures_to_kindle.sh --dry-run
  tools/sync_pictures_to_kindle.sh --host 192.168.15.244
USAGE
}

shell_quote() {
  # POSIX-safe single-quote escaping.
  # shellcheck disable=SC2001
  printf "'%s'" "$(printf "%s" "$1" | sed "s/'/'\"'\"'/g")"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --host) [ $# -ge 2 ] || { echo "error: --host requires a value" >&2; exit 2; }; HOST="$2"; shift 2 ;;
    --user) [ $# -ge 2 ] || { echo "error: --user requires a value" >&2; exit 2; }; USER="$2"; shift 2 ;;
    --local-dir) [ $# -ge 2 ] || { echo "error: --local-dir requires a value" >&2; exit 2; }; LOCAL_DIR="$2"; shift 2 ;;
    --remote-dir) [ $# -ge 2 ] || { echo "error: --remote-dir requires a value" >&2; exit 2; }; REMOTE_DIR="$2"; shift 2 ;;
    --pattern) [ $# -ge 2 ] || { echo "error: --pattern requires a value" >&2; exit 2; }; PATTERN="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift 1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "error: unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$LOCAL_DIR" in
  /*) ;;
  *) LOCAL_DIR="$PWD/$LOCAL_DIR" ;;
esac

if [ ! -d "$LOCAL_DIR" ]; then
  echo "error: local dir not found: $LOCAL_DIR" >&2
  exit 2
fi

SSH="ssh -o BatchMode=yes -o ConnectTimeout=5"
TARGET="${USER}@${HOST}"

echo "Target: ${TARGET}:${REMOTE_DIR}"
echo "Local:  ${LOCAL_DIR} (${PATTERN})"
echo "Mode:   $([ "$DRY_RUN" -eq 1 ] && echo DRY-RUN || echo APPLY)"

# Ensure we can reach the Kindle and the remote dir exists.
$SSH "$TARGET" "mkdir -p $(shell_quote "$REMOTE_DIR")"

# Prefer rsync if available on both ends.
if command -v rsync >/dev/null 2>&1 && $SSH "$TARGET" "command -v rsync >/dev/null 2>&1"; then
  echo "Using rsync (fast path)"
  # Progress UX:
  # - rsync v3+: --info=progress2 gives overall progress; --info=name0 prints filenames
  # - rsync v2.6.x (macOS default): --info=* is unsupported; use --progress instead (per-file progress)
  rsync_ver="$(rsync --version 2>/dev/null | head -n 1 | awk '{print $3}' || echo "")"
  rsync_major="${rsync_ver%%.*}"
  # IMPORTANT: do NOT use -a (archive) when syncing to /mnt/us (often vfat).
  # -a implies -o/-g (preserve owner/group) which triggers chown() and fails with EPERM.
  BASE_OPTS=(-rtv --delete --checksum --human-readable)
  if [[ "$rsync_major" =~ ^[0-9]+$ ]] && [ "$rsync_major" -ge 3 ]; then
    RSYNC_OPTS=("${BASE_OPTS[@]}" --info=progress2 --info=name0)
  else
    RSYNC_OPTS=("${BASE_OPTS[@]}" --progress)
  fi
  [ "$DRY_RUN" -eq 1 ] && RSYNC_OPTS+=(--dry-run)

  # Only sync managed files (pattern) to avoid deleting unrelated files remotely.
  # Include pattern, exclude everything else.
  rsync -e "$SSH" "${RSYNC_OPTS[@]}" \
    --include="$PATTERN" --exclude="*" \
    "${LOCAL_DIR}/" "${TARGET}:${REMOTE_DIR}/"
  exit 0
fi

echo "Using ssh+tar fallback (no rsync on Kindle)"

tmp_root="$(mktemp -d)"
trap 'rm -rf "$tmp_root"' EXIT
local_list="$tmp_root/local.txt"
remote_list="$tmp_root/remote.txt"

# Local list (basenames only, sorted).
( cd "$LOCAL_DIR" && ls -1 $PATTERN 2>/dev/null | LC_ALL=C sort ) >"$local_list" || true

# Remote list (basenames only, sorted).
$SSH "$TARGET" "cd $(shell_quote "$REMOTE_DIR") && ls -1 $PATTERN 2>/dev/null | LC_ALL=C sort" >"$remote_list" || true

local_count="$(wc -l <"$local_list" | tr -d ' ')"
remote_count="$(wc -l <"$remote_list" | tr -d ' ')"

echo "Local managed files:  $local_count"
echo "Remote managed files: $remote_count"

# Compute remote files that should be deleted (present remotely, absent locally).
to_delete="$tmp_root/to_delete.txt"
comm -23 "$remote_list" "$local_list" >"$to_delete" || true
del_count="$(wc -l <"$to_delete" | tr -d ' ')"

if [ "$del_count" -gt 0 ]; then
  echo "Will delete on Kindle: $del_count"
  if [ "$DRY_RUN" -eq 0 ]; then
    while IFS= read -r f; do
      [ -z "$f" ] && continue
      $SSH "$TARGET" "rm -f $(shell_quote "$REMOTE_DIR/$f")"
    done <"$to_delete"
  else
    head -n 20 "$to_delete" | sed 's/^/  - /'
    [ "$del_count" -gt 20 ] && echo "  ... ($((del_count - 20)) more)"
  fi
else
  echo "No remote deletions needed."
fi

# Upload current local set (overwrite is fine; avoids complex diffing without rsync).
if [ "$local_count" -eq 0 ]; then
  echo "No local files match '$PATTERN' — nothing to upload."
  exit 0
fi

echo "Uploading current set (overwrite-safe)…"
if [ "$DRY_RUN" -eq 0 ]; then
  # Stream a tar archive of ONLY the managed files into the remote dir.
  tar -C "$LOCAL_DIR" -cf - $(cat "$local_list") \
    | $SSH "$TARGET" "tar -C $(shell_quote "$REMOTE_DIR") -xf -"
else
  echo "(dry-run) would upload $local_count file(s)"
fi

echo "Sync complete."
