#!/usr/bin/env bash
# Phase 1: create the private S3 primary bucket and upload three sample files.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/00-env.sh"

echo "== 1. Create bucket $S3_BUCKET in $AWS_REGION"
if aws s3api head-bucket --bucket "$S3_BUCKET" >/dev/null 2>&1; then
  echo "Already exists, skipping."
else
  aws s3api create-bucket --bucket "$S3_BUCKET" --region "$AWS_REGION" \
    --create-bucket-configuration LocationConstraint="$AWS_REGION"
fi

echo "== 2. Block all public access"
aws s3api put-public-access-block --bucket "$S3_BUCKET" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

echo "== 3. Turn on versioning"
aws s3api put-bucket-versioning --bucket "$S3_BUCKET" \
  --versioning-configuration Status=Enabled

echo "== 4. Set default encryption (SSE-S3)"
aws s3api put-bucket-encryption --bucket "$S3_BUCKET" \
  --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'

echo "== 5. Make sample files (kept if they already exist)"
SAMPLES="$LAB_DIR/sample-data"
mkdir -p "$SAMPLES"
[ -f "$SAMPLES/readme.txt" ] || echo "Cross-cloud backup lab: S3 primary, GCS backup." > "$SAMPLES/readme.txt"
[ -f "$SAMPLES/sample.csv" ] || printf 'id,name,status\n1,alpha,active\n2,beta,inactive\n3,gamma,active\n' > "$SAMPLES/sample.csv"
[ -f "$SAMPLES/image.png" ] || base64 -d > "$SAMPLES/image.png" <<'PNG'
iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
PNG

echo "== 6. Upload to s3://$S3_BUCKET/$PREFIX/"
aws s3 cp "$SAMPLES/" "s3://$S3_BUCKET/$PREFIX/" --recursive --region "$AWS_REGION"

echo "== 7. Verify"
aws s3api get-public-access-block --bucket "$S3_BUCKET"
aws s3api get-bucket-versioning --bucket "$S3_BUCKET"
aws s3api get-bucket-encryption --bucket "$S3_BUCKET"
aws s3 ls "s3://$S3_BUCKET/$PREFIX/" --recursive
