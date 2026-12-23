#!/usr/bin/env bash
# Shared settings. Every other script loads this file, so names live in one place.

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Bucket names are globally unique, so make a random suffix once and reuse it.
SUFFIX_FILE="$LAB_DIR/.suffix"
if [ ! -s "$SUFFIX_FILE" ]; then
  printf '%04x%04x\n' "$RANDOM" "$RANDOM" > "$SUFFIX_FILE"
fi
SUFFIX="$(cat "$SUFFIX_FILE")"

export AWS_REGION="us-east-2"                       # Ohio, close to Chicago
export S3_BUCKET="training-primary-${SUFFIX}"
export GCS_LOCATION="us-central1"                   # Iowa
export GCS_BUCKET="training-backup-${SUFFIX}"
export PREFIX="lab-data"

# What the backup job may do in AWS: list and read the primary bucket, nothing else.
export S3_READ_POLICY='{
  "Version": "2012-10-17",
  "Statement": [
    {"Effect": "Allow", "Action": "s3:ListBucket",
     "Resource": "arn:aws:s3:::'"$S3_BUCKET"'"},
    {"Effect": "Allow", "Action": "s3:GetObject",
     "Resource": "arn:aws:s3:::'"$S3_BUCKET"'/*"}
  ]
}'
