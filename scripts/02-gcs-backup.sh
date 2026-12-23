#!/usr/bin/env bash
# Phase 2: create the private GCS backup bucket and a dedicated service account.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/00-env.sh"

PROJECT="$(gcloud config get-value project 2>/dev/null || true)"
if [ -z "$PROJECT" ] || [ "$PROJECT" = "(unset)" ]; then
  echo "No project set. Run: gcloud config set project YOUR_PROJECT_ID" >&2
  exit 1
fi
SA_NAME="s3-to-gcs-backup"
SA_EMAIL="${SA_NAME}@${PROJECT}.iam.gserviceaccount.com"

echo "== 1. Enable the APIs we need in $PROJECT"
gcloud services enable storage.googleapis.com iam.googleapis.com \
  iamcredentials.googleapis.com --project "$PROJECT"

echo "== 2. Create bucket $GCS_BUCKET in $GCS_LOCATION"
if gcloud storage buckets describe "gs://$GCS_BUCKET" >/dev/null 2>&1; then
  echo "Already exists, skipping."
else
  gcloud storage buckets create "gs://$GCS_BUCKET" --project "$PROJECT" \
    --location "$GCS_LOCATION" --default-storage-class STANDARD \
    --uniform-bucket-level-access --public-access-prevention
fi

echo "== 3. Turn on versioning"
gcloud storage buckets update "gs://$GCS_BUCKET" --versioning

echo "== 4. Create service account $SA_NAME"
if gcloud iam service-accounts describe "$SA_EMAIL" --project "$PROJECT" >/dev/null 2>&1; then
  echo "Already exists, skipping."
else
  gcloud iam service-accounts create "$SA_NAME" --project "$PROJECT" \
    --display-name "S3 to GCS backup" \
    --description "Lab identity for copying S3 objects to GCS"
fi

echo "== 5. Let it add and read objects, on this bucket only"
for ROLE in roles/storage.objectCreator roles/storage.objectViewer; do
  # A new service account can take a few seconds to be visible, so retry.
  for TRY in 1 2 3 4 5 6; do
    if gcloud storage buckets add-iam-policy-binding "gs://$GCS_BUCKET" \
      --member "serviceAccount:$SA_EMAIL" --role "$ROLE" >/dev/null; then
      echo "Granted $ROLE"
      break
    fi
    if [ "$TRY" = 6 ]; then echo "Could not grant $ROLE" >&2; exit 1; fi
    echo "Not ready yet, trying again in 10 seconds..."
    sleep 10
  done
done

echo "== 6. Verify"
gcloud storage buckets describe "gs://$GCS_BUCKET" \
  --format="yaml(name,location,default_storage_class,public_access_prevention,uniform_bucket_level_access,versioning_enabled)"
echo "-- Roles held by $SA_NAME on this bucket:"
gcloud storage buckets get-iam-policy "gs://$GCS_BUCKET" \
  --flatten="bindings[].members" \
  --format="value(bindings.role,bindings.members)" | grep "$SA_EMAIL"
