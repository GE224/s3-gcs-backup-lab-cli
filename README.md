# Cross-Cloud Backup: Amazon S3 to Google Cloud Storage

Files live in a private S3 bucket. Each backup run copies them to a new dated folder in Google Cloud Storage, using temporary logins with limited permissions. I tested it by deleting a file, editing a file, and restoring both from the other cloud.

```mermaid
flowchart LR
  A["Amazon S3<br/>primary bucket<br/>us-east-2"] -->|"read-only role<br/>1-hour login"| R["rclone<br/>04-backup.sh"]
  R -->|"add and read only<br/>1-hour token"| G["Google Cloud Storage<br/>snapshots/date-time/<br/>us-central1"]
  G -->|"05-validate-restore.sh"| T["Restore folder<br/>checked by checksum"]
  T -.->|"put back by a person"| A
```

## What it does

- **Private buckets on both sides:** public access blocked, encryption and versioning on.
- **No stored keys for the backup job:** it assumes an AWS role and impersonates a Google service account. Both logins last about an hour.
- **Least privilege:** the job can read S3 but not change it. It can add and read backups but not replace or delete them.
- **Dated snapshots:** every run writes a full copy to a new folder.
- **Tested restores:** a script restores any snapshot and checks each file.

## Scripts

| Script | What it does |
|---|---|
| `00-env.sh` | Shared names, regions and the S3 read policy |
| `01-s3-primary.sh` | Creates and secures the S3 bucket, uploads sample files |
| `02-gcs-backup.sh` | Creates and secures the GCS bucket and service account |
| `03-access.sh` | Creates the read-only role, then tests what the job can and can't do |
| `04-backup.sh` | Copies S3 to a new snapshot; `--dry-run` previews it |
| `05-validate-restore.sh` | Restores the newest snapshot, or one you name, and checks it |
| `06-teardown.sh` | Deletes everything the lab created |
| `rclone-env.sh` | Gets the temporary logins; used by the other scripts |

## Run it

You need the AWS CLI, Google Cloud CLI and rclone, signed in to an AWS account and a Google Cloud project with billing on.

```bash
bash scripts/01-s3-primary.sh
bash scripts/02-gcs-backup.sh
bash scripts/03-access.sh
bash scripts/04-backup.sh --dry-run
bash scripts/04-backup.sh
bash scripts/05-validate-restore.sh
```

## Checking the permissions

The access test includes a write to S3 that must be denied.

![Access tests: both clouds readable, S3 write denied](screenshots/05-access-tests.png)

## Breaking it on purpose

My first version copied everything into one folder, `lab-data/`. Screenshots 06 to 13 are from that version.

### Test 1: a file is deleted from S3

I deleted `sample.csv` from S3 and ran the backup again. Google kept its copy, because the job uses `rclone copy`, not `sync`.

![Two files checked in S3, three still in GCS](screenshots/11-deleted-in-s3-safe-in-gcs.png)

I restored it from Google and put it back in S3.

![sample.csv back in S3](screenshots/12b-recovered-from-gcs.png)

### Test 2: a file is edited in S3

The next backup failed with a 403. Google treats overwriting a file as replacing it, which needs `storage.objects.delete`, and the service account doesn't have that.

![403: missing storage.objects.delete](screenshots/13-edit-test.png)

The log showed a second error. The file I had just recovered had a new modified time, and updating that time on the backup was refused for the same reason.

### The fix

Adding delete permission would have worked, but a leaked login could then delete the backups. Instead, each run now writes to a new dated folder, so nothing is ever replaced. The permissions stayed the same.

![Two dated snapshots](screenshots/15-two-snapshots.png)

This also makes it possible to go back in time. Here S3 has moved on to Version 3, and the older snapshot still restores Version 2.

![Older version restored](screenshots/16-restore-older-version.png)

**Trade-off:** every snapshot is a full copy, so storage grows with each run.

## What I would add for production

- A schedule on a server or managed job with its own identity, set by how much data the business can afford to lose (RPO)
- Alerts for failed runs, late runs and sudden drops in file count
- A lifecycle rule to delete old snapshots, and a retention policy to protect recent ones
- Regular restore drills, timed against the recovery target (RTO)
- For large data, a managed transfer service, and a check on AWS egress costs

## Clean up

```bash
bash scripts/06-teardown.sh
```
