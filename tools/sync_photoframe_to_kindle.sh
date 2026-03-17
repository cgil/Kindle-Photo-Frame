#!/bin/bash
#
# Sync photoframe runtime scripts to a Kindle over SSH (rsync-based).
#
# Why:
# - `scp -r photoframe/ ...` never deletes removed files on the Kindle.
# - This script mirrors your local `photoframe/` directory to `/mnt/us/photoframe/`.
#
# Safety:
# - Uses rsync --delete, but protects runtime artifacts via excludes (logs/pidfile).
# - By default it does NOT overwrite remote config.sh (so device-specific config stays put).
#   Use --with-config if you want to sync config.sh too.
#
set -euo pipefail

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd -P)"

HOST="${KINDLE_HOST:-kindle}"
USER="${KINDLE_USER:-root}"
USERSTORE="${KINDLE_USERSTORE:-/mnt/us}"
LOCAL_DIR="${KINDLE_LOCAL_RUNTIME_DIR:-$REPO_ROOT/photoframe}"
REMOTE_DIR="${KINDLE_PHOTOFRAME_DIR:-$USERSTORE/photoframe}"
WITH_CONFIG=0
DRY_RUN=0

usage() {
  cat <<'USAGE'
Usage:
  tools/sync_photoframe_to_kindle.sh [--host HOST] [--user USER]
                                    [--local-dir DIR] [--remote-dir DIR]
                                    [--with-config] [--dry-run]

Defaults:
  --host kindle
  --user root
  --local-dir repo-root/photoframe
  --remote-dir /mnt/us/photoframe

Environment overrides:
  KINDLE_HOST, KINDLE_USER, KINDLE_USERSTORE, KINDLE_PHOTOFRAME_DIR,
  KINDLE_LOCAL_RUNTIME_DIR

Examples:
  tools/sync_photoframe_to_kindle.sh
  tools/sync_photoframe_to_kindle.sh --dry-run
  tools/sync_photoframe_to_kindle.sh --with-config
USAGE
}

shell_quote() {
  # POSIX-safe single-quote escaping.
  printf "'%s'" "$(printf "%s" "$1" | sed "s/'/'\"'\"'/g")"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --host) [ $# -ge 2 ] || { echo "error: --host requires a value" >&2; exit 2; }; HOST="$2"; shift 2 ;;
    --user) [ $# -ge 2 ] || { echo "error: --user requires a value" >&2; exit 2; }; USER="$2"; shift 2 ;;
    --local-dir) [ $# -ge 2 ] || { echo "error: --local-dir requires a value" >&2; exit 2; }; LOCAL_DIR="$2"; shift 2 ;;
    --remote-dir) [ $# -ge 2 ] || { echo "error: --remote-dir requires a value" >&2; exit 2; }; REMOTE_DIR="$2"; shift 2 ;;
    --with-config) WITH_CONFIG=1; shift 1 ;;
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
REMOTE_CONFIG_PATH="${REMOTE_DIR%/}/config.sh"
KEEP_REMOTE_CONFIG=0

echo "Target: ${TARGET}:${REMOTE_DIR}"
echo "Local:  ${LOCAL_DIR}/"
echo "Mode:   $([ "$DRY_RUN" -eq 1 ] && echo DRY-RUN || echo APPLY)"

# Ensure we can reach the Kindle and the remote dir exists.
$SSH "$TARGET" "mkdir -p $(shell_quote "$REMOTE_DIR")"

if [ "$WITH_CONFIG" -eq 0 ] && $SSH "$TARGET" "test -f $(shell_quote "$REMOTE_CONFIG_PATH")"; then
  KEEP_REMOTE_CONFIG=1
fi

if [ "$KEEP_REMOTE_CONFIG" -eq 1 ]; then
  echo "Config: keep remote config.sh"
else
  echo "Config: sync config.sh"
fi

if ! command -v rsync >/dev/null 2>&1; then
  echo "error: rsync not found locally. Install rsync or use scp." >&2
  exit 2
fi
if ! $SSH "$TARGET" "command -v rsync >/dev/null 2>&1"; then
  echo "error: rsync not found on Kindle. Install rsync or use scp." >&2
  exit 2
fi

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

# Protect runtime artifacts from deletion and syncing.
EXCLUDES=(
  "--exclude=*.log"
  "--exclude=*.daemon.log"
  "--exclude=fbink.log"
  "--exclude=pidfile"
)

# By default, keep the Kindle's config.sh (it's the user's device config).
if [ "$KEEP_REMOTE_CONFIG" -eq 1 ]; then
  EXCLUDES+=("--exclude=config.sh")
fi

echo "Syncing photoframe runtime…"
rsync -e "$SSH" "${RSYNC_OPTS[@]}" \
  "${EXCLUDES[@]}" \
  "${LOCAL_DIR}/" "${TARGET}:${REMOTE_DIR}/"

echo "Setting execute bits…"
if [ "$DRY_RUN" -eq 0 ]; then
  $SSH "$TARGET" "chmod +x $(shell_quote "$REMOTE_DIR")/*.sh 2>/dev/null || true"
fi

echo "Done."
