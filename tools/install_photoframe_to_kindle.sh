#!/bin/bash
#
# First-time install / straightforward redeploy helper for the Kindle photoframe.
# Uses plain SSH + tar so it works even when rsync is not available on the Kindle.
#
set -euo pipefail

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd -P)"

HOST="${KINDLE_HOST:-kindle}"
USER="${KINDLE_USER:-root}"
USERSTORE="${KINDLE_USERSTORE:-/mnt/us}"
DOCUMENTS_DIR="${KINDLE_DOCUMENTS_DIR:-}"
PHOTOFRAME_DIR="${KINDLE_PHOTOFRAME_DIR:-}"
PICTURES_DIR="${KINDLE_PICTURES_DIR:-}"
SCRIPTLET_PATH="${KINDLE_SCRIPTLET_PATH:-}"
DOCUMENTS_DIR_SET=0
PHOTOFRAME_DIR_SET=0
PICTURES_DIR_SET=0
SCRIPTLET_PATH_SET=0
DRY_RUN=0

usage() {
  cat <<'USAGE'
Usage:
  tools/install_photoframe_to_kindle.sh [--host HOST] [--user USER]
                                        [--userstore DIR] [--documents-dir DIR]
                                        [--photoframe-dir DIR] [--pictures-dir DIR]
                                        [--scriptlet-path PATH] [--dry-run]

Defaults:
  --host kindle
  --user root
  --userstore /mnt/us
  --documents-dir /mnt/us/documents
  --photoframe-dir /mnt/us/photoframe
  --pictures-dir /mnt/us/documents/pictures
  --scriptlet-path /mnt/us/documents/Toggle Photoframe.sh

Environment overrides:
  KINDLE_HOST, KINDLE_USER, KINDLE_USERSTORE, KINDLE_DOCUMENTS_DIR,
  KINDLE_PHOTOFRAME_DIR, KINDLE_PICTURES_DIR, KINDLE_SCRIPTLET_PATH

Examples:
  tools/install_photoframe_to_kindle.sh
  KINDLE_HOST=192.168.15.244 tools/install_photoframe_to_kindle.sh
  tools/install_photoframe_to_kindle.sh --scriptlet-path "/mnt/us/documents/Toggle Photoframe.sh"
USAGE
}

shell_quote() {
  printf "'%s'" "$(printf "%s" "$1" | sed "s/'/'\"'\"'/g")"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --host) [ $# -ge 2 ] || { echo "error: --host requires a value" >&2; exit 2; }; HOST="$2"; shift 2 ;;
    --user) [ $# -ge 2 ] || { echo "error: --user requires a value" >&2; exit 2; }; USER="$2"; shift 2 ;;
    --userstore) [ $# -ge 2 ] || { echo "error: --userstore requires a value" >&2; exit 2; }; USERSTORE="$2"; shift 2 ;;
    --documents-dir) [ $# -ge 2 ] || { echo "error: --documents-dir requires a value" >&2; exit 2; }; DOCUMENTS_DIR="$2"; DOCUMENTS_DIR_SET=1; shift 2 ;;
    --photoframe-dir) [ $# -ge 2 ] || { echo "error: --photoframe-dir requires a value" >&2; exit 2; }; PHOTOFRAME_DIR="$2"; PHOTOFRAME_DIR_SET=1; shift 2 ;;
    --pictures-dir) [ $# -ge 2 ] || { echo "error: --pictures-dir requires a value" >&2; exit 2; }; PICTURES_DIR="$2"; PICTURES_DIR_SET=1; shift 2 ;;
    --scriptlet-path) [ $# -ge 2 ] || { echo "error: --scriptlet-path requires a value" >&2; exit 2; }; SCRIPTLET_PATH="$2"; SCRIPTLET_PATH_SET=1; shift 2 ;;
    --dry-run) DRY_RUN=1; shift 1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "error: unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

[ "$DOCUMENTS_DIR_SET" -eq 1 ] || DOCUMENTS_DIR="${DOCUMENTS_DIR:-$USERSTORE/documents}"
[ "$PHOTOFRAME_DIR_SET" -eq 1 ] || PHOTOFRAME_DIR="${PHOTOFRAME_DIR:-$USERSTORE/photoframe}"
[ "$PICTURES_DIR_SET" -eq 1 ] || PICTURES_DIR="${PICTURES_DIR:-$DOCUMENTS_DIR/pictures}"
[ "$SCRIPTLET_PATH_SET" -eq 1 ] || SCRIPTLET_PATH="${SCRIPTLET_PATH:-$DOCUMENTS_DIR/Toggle Photoframe.sh}"

SSH="ssh -o BatchMode=yes -o ConnectTimeout=5"
TARGET="${USER}@${HOST}"
LOCAL_PHOTOFRAME_DIR="$REPO_ROOT/photoframe"
LOCAL_SCRIPTLET="$REPO_ROOT/Toggle Photoframe.sh"
SCRIPTLET_DIR="$(dirname "$SCRIPTLET_PATH")"
SCRIPTLET_CONFIG_PATH="$SCRIPTLET_DIR/.photoframe-scriptlet.conf"

[ -d "$LOCAL_PHOTOFRAME_DIR" ] || { echo "error: local photoframe dir not found: $LOCAL_PHOTOFRAME_DIR" >&2; exit 2; }
[ -f "$LOCAL_SCRIPTLET" ] || { echo "error: local scriptlet not found: $LOCAL_SCRIPTLET" >&2; exit 2; }

echo "Target:    ${TARGET}"
echo "Userstore: ${USERSTORE}"
echo "Runtime:   ${PHOTOFRAME_DIR}"
echo "Pictures:  ${PICTURES_DIR}"
echo "Scriptlet: ${SCRIPTLET_PATH}"
echo "Mode:      $([ "$DRY_RUN" -eq 1 ] && echo DRY-RUN || echo APPLY)"

if [ "$DRY_RUN" -eq 1 ]; then
  echo "Would create remote directories and copy photoframe runtime + scriptlet."
  exit 0
fi

$SSH "$TARGET" "mkdir -p $(shell_quote "$PHOTOFRAME_DIR") $(shell_quote "$DOCUMENTS_DIR") $(shell_quote "$PICTURES_DIR")"

echo "Uploading photoframe runtime..."
tar -C "$LOCAL_PHOTOFRAME_DIR" -cf - . \
  | $SSH "$TARGET" "tar -C $(shell_quote "$PHOTOFRAME_DIR") -xf -"

echo "Uploading toggle scriptlet..."
cat "$LOCAL_SCRIPTLET" \
  | $SSH "$TARGET" "cat > $(shell_quote "$SCRIPTLET_PATH")"

echo "Writing scriptlet config..."
printf 'PHOTOFRAME_DIR=%s\n' "$(shell_quote "$PHOTOFRAME_DIR")" \
  | $SSH "$TARGET" "cat > $(shell_quote "$SCRIPTLET_CONFIG_PATH")"

echo "Setting execute bits..."
$SSH "$TARGET" "chmod +x $(shell_quote "$PHOTOFRAME_DIR")/*.sh $(shell_quote "$SCRIPTLET_PATH") 2>/dev/null || true"

echo "Install complete."
