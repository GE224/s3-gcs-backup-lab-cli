#!/usr/bin/env bash
# Phase 3: read-only access to S3, short-lived access to GCS, then test both.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/00-env.sh"
ROLE_NAME="s3-gcs-backup-reader"

if [ -n "${BACKUP_LOGINS_LOADED:-}" ]; then
  echo "This terminal is using the backup logins. Open a new one and run this again." >&2
  exit 1
fi

ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
ARN="$(aws sts get-caller-identity --query Arn --output text)"
PROJECT="$(gcloud config get-value project 2>/dev/null)"
MY_GOOGLE_LOGIN="$(gcloud config get-value account 2>/dev/null)"
SA_EMAIL="s3-to-gcs-backup@${PROJECT}.iam.gserviceaccount.com"

if [[ "$ARN" == *:root ]]; then
  echo "== 1. Signed in as root, which can't assume roles, so no role is created"
  echo "== 2. Will use a one-hour session limited to reading $S3_BUCKET"
  # This kind of session needs a permanent access key, so check that early.
  if ! aws sts get-federation-token --name s3-gcs-backup \
      --policy "$S3_READ_POLICY" --duration-seconds 900 >/dev/null; then
    echo "AWS refused the limited session. See the error above." >&2
    exit 1
  fi
else
  echo "== 1. Create the AWS role $ROLE_NAME"
  if aws iam get-role --role-name "$ROLE_NAME" >/dev/null 2>&1; then
    echo "Already exists, skipping."
  else
    aws iam create-role --role-name "$ROLE_NAME" \
      --description "Reads the S3 primary bucket for the GCS backup lab" \
      --assume-role-policy-document '{
        "Version": "2012-10-17",
        "Statement": [{
          "Effect": "Allow",
          "Principal": {"AWS": "arn:aws:iam::'"$ACCOUNT"':root"},
          "Action": "sts:AssumeRole"
        }]
      }' >/dev/null
    echo "Created."
  fi

  echo "== 2. Let the role list and read $S3_BUCKET, nothing else"
  aws iam put-role-policy --role-name "$ROLE_NAME" \
    --policy-name read-primary-bucket --policy-document "$S3_READ_POLICY"
fi

echo "== 3. Let your Google login act as the backup service account"
gcloud iam service-accounts add-iam-policy-binding "$SA_EMAIL" \
  --project "$PROJECT" --member "user:$MY_GOOGLE_LOGIN" \
  --role roles/iam.serviceAccountTokenCreator --condition=None >/dev/null
echo "Done."

echo "== 4. Get short-lived logins (new permissions can take a minute or two)"
for TRY in $(seq 1 12); do
  if source "$HERE/rclone-env.sh" 2>/tmp/backup-login-error; then
    echo "Got both."
    break
  fi
  if [ "$TRY" = 12 ]; then cat /tmp/backup-login-error >&2; exit 1; fi
  echo "Not ready yet, trying again in 15 seconds..."
  sleep 15
done

echo "== 5. Test: read S3 (should list three files)"
for TRY in 1 2 3 4 5 6; do
  if rclone ls "awssource:$S3_BUCKET/$PREFIX" --retries 1; then break; fi
  if [ "$TRY" = 6 ]; then echo "Still can't read S3." >&2; exit 1; fi
  echo "Not ready yet, trying again in 10 seconds..."
  sleep 10
done

echo "== 6. Test: read GCS (empty for now, so no files listed)"
rclone ls "gcsbackup:$GCS_BUCKET"
echo "Connected to GCS."

echo "== 7. Test: write to S3 (should be denied)"
if OUT="$(aws s3 cp "$LAB_DIR/sample-data/readme.txt" "s3://$S3_BUCKET/$PREFIX/should-fail.txt" 2>&1)"; then
  echo "PROBLEM: the write worked, so this login is not read-only." >&2
  exit 1
elif grep -q AccessDenied <<< "$OUT"; then
  echo "AccessDenied, as expected. The backup job can't change the primary."
else
  echo "Failed for another reason: $OUT" >&2
  exit 1
fi
