#!/usr/bin/env bash
# Phase 5: restore a snapshot from GCS and prove the files are good.
#   Newest snapshot:   bash scripts/05-validate-restore.sh
#   Choose a snapshot: bash scripts/05-validate-restore.sh 20261222-224500
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "== 1. Get short-lived logins for both clouds"
source "$HERE/rclone-env.sh"
SOURCE="awssource:$S3_BUCKET/$PREFIX"
SNAPSHOTS="gcsbackup:$GCS_BUCKET/snapshots"

echo "== 2. Choose a snapshot"
AVAILABLE="$(rclone lsf "$SNAPSHOTS" --dirs-only | tr -d / | sort)"
if [ -z "$AVAILABLE" ]; then echo "No snapshots yet. Run 04-backup.sh first." >&2; exit 1; fi
SNAPSHOT="${1:-$(tail -n 1 <<< "$AVAILABLE")}"
if ! grep -qx -- "$SNAPSHOT" <<< "$AVAILABLE"; then
  echo "No snapshot called $SNAPSHOT. Available:" >&2
  echo "$AVAILABLE" >&2
  exit 1
fi
echo "Using $SNAPSHOT"
BACKUP="$SNAPSHOTS/$SNAPSHOT"

echo "== 3. Compare it with S3 as it is now"
echo "   (= same, * changed since, + new in S3, - gone from S3)"
rclone check "$SOURCE" "$BACKUP" --combined - --log-level CRITICAL 2>/dev/null || true

echo "== 4. Restore from GCS only"
RESTORE="$LAB_DIR/restore-test/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$RESTORE"
START=$SECONDS
rclone copy "$BACKUP" "$RESTORE"
echo "Restored $(find "$RESTORE" -type f | wc -l) files in $((SECONDS - START)) seconds"

echo "== 5. Check the restored files against the snapshot (= means identical)"
if ! rclone check "$BACKUP" "$RESTORE" --combined - --log-level ERROR; then
  echo "RESTORE TEST FAILED" >&2
  exit 1
fi

echo "== 6. Open a restored file"
cat "$RESTORE/readme.txt"
echo "RESTORE TEST PASSED ($SNAPSHOT)"
