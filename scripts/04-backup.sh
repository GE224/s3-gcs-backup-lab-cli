#!/usr/bin/env bash
# Phase 4: copy the S3 files to a new dated folder (a snapshot) in GCS.
#   Preview:  bash scripts/04-backup.sh --dry-run
#   For real: bash scripts/04-backup.sh
#
# Why dated folders: the backup login can add files but can't replace or delete
# them. Every run writes to a new folder, so old backups are never touched.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

case "${1:-}" in
  "")        MODE="copy";    EXTRA=() ;;
  --dry-run) MODE="dry-run"; EXTRA=(--dry-run) ;;
  *) echo "Usage: bash scripts/04-backup.sh [--dry-run]" >&2; exit 1 ;;
esac

echo "== 1. Get short-lived logins for both clouds"
source "$HERE/rclone-env.sh"

STAMP="$(date +%Y%m%d-%H%M%S)"
SOURCE="awssource:$S3_BUCKET/$PREFIX"
DEST="gcsbackup:$GCS_BUCKET/snapshots/$STAMP"
mkdir -p "$LAB_DIR/logs"
LOG="$LAB_DIR/logs/$MODE-$STAMP.log"

COUNT="$(rclone lsf "$SOURCE" --recursive --files-only | wc -l)"
if [ "$COUNT" -eq 0 ]; then
  echo "S3 has no files to back up. Stopping, because that looks wrong." >&2
  exit 1
fi

echo "== 2. Run ($MODE)"
echo "From: $SOURCE ($COUNT files)"
echo "To:   $DEST"
if ! rclone copy "$SOURCE" "$DEST" ${EXTRA[@]+"${EXTRA[@]}"} \
    --transfers 4 --checkers 8 --log-level INFO --log-file "$LOG"; then
  echo "FAILED. Snapshot $STAMP may be incomplete. Log:" >&2
  cat "$LOG" >&2
  exit 1
fi
cat "$LOG"

if [ "$MODE" = "copy" ]; then
  echo "== 3. Check the snapshot against S3 (= means identical)"
  rclone check "$SOURCE" "$DEST" --combined - --log-level ERROR
fi

echo "== 4. Snapshots in GCS"
rclone lsf "gcsbackup:$GCS_BUCKET/snapshots" --dirs-only 2>/dev/null || true
echo "Finished ($MODE). Log saved in logs/$(basename "$LOG")"
