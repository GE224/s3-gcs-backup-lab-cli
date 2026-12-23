#!/usr/bin/env bash
# Load with:  source scripts/rclone-env.sh
# Gives rclone short-lived logins for both clouds. They last about an hour and
# live only in this terminal session. Nothing is written to disk.

source "$(dirname "${BASH_SOURCE[0]}")/00-env.sh"
export AWS_ROLE_NAME="s3-gcs-backup-reader"

load_backup_logins() {
  local project account arn creds token

  # Start from your own AWS login, not a temporary one from an earlier load.
  if [ -n "${BACKUP_LOGINS_LOADED:-}" ]; then
    unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN BACKUP_LOGINS_LOADED
  fi

  # AWS: swap your login for a temporary, read-only one.
  arn="$(aws sts get-caller-identity --query Arn --output text)" || return 1
  if [[ "$arn" == *:root ]]; then
    # Root can't assume roles, so ask for a session limited by the same policy.
    creds="$(aws sts get-federation-token --name s3-gcs-backup \
      --policy "$S3_READ_POLICY" --duration-seconds 3600 \
      --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken]' \
      --output text)" || return 1
  else
    account="$(aws sts get-caller-identity --query Account --output text)" || return 1
    creds="$(aws sts assume-role \
      --role-arn "arn:aws:iam::${account}:role/${AWS_ROLE_NAME}" \
      --role-session-name s3-gcs-backup \
      --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken]' \
      --output text)" || return 1
  fi

  # Google: get a token for the backup service account, without a key file.
  project="$(gcloud config get-value project 2>/dev/null)" || return 1
  token="$(gcloud auth print-access-token \
    --impersonate-service-account="s3-to-gcs-backup@${project}.iam.gserviceaccount.com" \
    --verbosity=error)" || return 1

  read -r AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN <<< "$creds"
  export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
  export BACKUP_LOGINS_LOADED=1

  # rclone reads remotes from variables named RCLONE_CONFIG_<REMOTE>_<OPTION>.
  export RCLONE_CONFIG="/notfound"   # no config file needed
  export RCLONE_CONFIG_AWSSOURCE_TYPE="s3"
  export RCLONE_CONFIG_AWSSOURCE_PROVIDER="AWS"
  export RCLONE_CONFIG_AWSSOURCE_ENV_AUTH="true"
  export RCLONE_CONFIG_AWSSOURCE_REGION="$AWS_REGION"

  export RCLONE_CONFIG_GCSBACKUP_TYPE="google cloud storage"
  export RCLONE_CONFIG_GCSBACKUP_ACCESS_TOKEN="$token"
  export RCLONE_CONFIG_GCSBACKUP_BUCKET_POLICY_ONLY="true"
  export RCLONE_CONFIG_GCSBACKUP_NO_CHECK_BUCKET="true"
}

load_backup_logins
