#!/usr/bin/env bash
# Delete everything this lab created. This can't be undone.
# Keeps: the lab-admin user, your Google Cloud project, and your local files.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/00-env.sh"
ROLE_NAME="s3-gcs-backup-reader"

if [ -n "${BACKUP_LOGINS_LOADED:-}" ]; then
  echo "This terminal is using the backup logins. Open a new one and run this again." >&2
  exit 1
fi
WHO="$(aws sts get-caller-identity --query Arn --output text)"
PROJECT="$(gcloud config get-value project 2>/dev/null)"
SA_EMAIL="s3-to-gcs-backup@${PROJECT}.iam.gserviceaccount.com"

echo "Signed in to AWS as: ${WHO##*:}"
echo "Google project:      $PROJECT"
echo "This will permanently delete:"
echo "  S3 bucket        $S3_BUCKET (every file and old version)"
echo "  GCS bucket       $GCS_BUCKET (every snapshot)"
echo "  AWS role         $ROLE_NAME"
echo "  Service account  s3-to-gcs-backup"
read -rp "Type delete to continue: " ANSWER
if [ "$ANSWER" != "delete" ]; then echo "Stopped. Nothing was deleted."; exit 0; fi

echo "== 1. S3 bucket"
if aws s3api head-bucket --bucket "$S3_BUCKET" >/dev/null 2>&1; then
  # Versioning keeps old versions and delete markers, so remove each one first.
  for KIND in Versions DeleteMarkers; do
    aws s3api list-object-versions --bucket "$S3_BUCKET" \
      --query "$KIND[].[Key,VersionId]" --output text |
    while IFS=$'\t' read -r KEY VERSION; do
      if [ -z "${VERSION:-}" ]; then continue; fi   # an empty list prints "None"
      aws s3api delete-object --bucket "$S3_BUCKET" \
        --key "$KEY" --version-id "$VERSION" >/dev/null
      echo "Deleted $KEY ($KIND)"
    done
  done
  aws s3api delete-bucket --bucket "$S3_BUCKET" --region "$AWS_REGION"
  echo "Bucket deleted."
else
  echo "Not found, skipping."
fi

echo "== 2. AWS role"
if aws iam get-role --role-name "$ROLE_NAME" >/dev/null 2>&1; then
  aws iam delete-role-policy --role-name "$ROLE_NAME" --policy-name read-primary-bucket
  aws iam delete-role --role-name "$ROLE_NAME"
  echo "Role deleted."
else
  echo "Not found, skipping."
fi

echo "== 3. GCS bucket"
if gcloud storage buckets describe "gs://$GCS_BUCKET" >/dev/null 2>&1; then
  # Turn off soft delete so deleted files aren't kept (and billed) for days.
  gcloud storage buckets update "gs://$GCS_BUCKET" --clear-soft-delete
  gcloud storage rm --recursive "gs://$GCS_BUCKET"
else
  echo "Not found, skipping."
fi

echo "== 4. Google service account"
if gcloud iam service-accounts describe "$SA_EMAIL" --project "$PROJECT" >/dev/null 2>&1; then
  gcloud iam service-accounts delete "$SA_EMAIL" --project "$PROJECT" --quiet
else
  echo "Not found, skipping."
fi

echo "== 5. Check that it's all gone"
LEFT=0
if aws s3api head-bucket --bucket "$S3_BUCKET" >/dev/null 2>&1; then echo "STILL THERE: S3 bucket"; LEFT=1; else echo "Gone: S3 bucket"; fi
if aws iam get-role --role-name "$ROLE_NAME" >/dev/null 2>&1; then echo "STILL THERE: AWS role"; LEFT=1; else echo "Gone: AWS role"; fi
if gcloud storage buckets describe "gs://$GCS_BUCKET" >/dev/null 2>&1; then echo "STILL THERE: GCS bucket"; LEFT=1; else echo "Gone: GCS bucket"; fi
if gcloud iam service-accounts describe "$SA_EMAIL" --project "$PROJECT" >/dev/null 2>&1; then echo "STILL THERE: service account"; LEFT=1; else echo "Gone: service account"; fi
if [ "$LEFT" = 1 ]; then exit 1; fi
echo "TEARDOWN COMPLETE"
