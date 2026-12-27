# AWS S3 versioning detection and remediation lab

This lab uses a CloudTrail `CreateBucket` event to enforce S3 Versioning on one private demonstration bucket. EventBridge filters successful creation events by account, region, and bucket name. A Python Lambda checks the current setting, enables versioning when needed, and records the source event ID so the action can be audited.

In the live AWS run, Lambda logged successful remediation 16.4 seconds after bucket creation. The CloudTrail and Lambda event IDs matched, and the S3 API independently confirmed versioning was enabled. See the [live demo report](docs/demo-report.md) for the evidence and what happened on the first attempt.

```mermaid
flowchart LR
    A[Create private lab bucket] --> B[CloudTrail write management event]
    B --> C[EventBridge default bus rule]
    C --> D[Python Lambda]
    D --> E[Read and enable S3 versioning]
    D --> F[CloudWatch decision log]
```

## Run the local checks

From the project directory, use Python 3 and Terraform. The tests use synthetic events and mocked AWS APIs, so they run without AWS credentials. Terraform initialization downloads the pinned providers.

```bash
python3 -m unittest discover -s tests -v
bash -n scripts/demo.sh
terraform -chdir=infra init -backend=false -lockfile=readonly
terraform -chdir=infra fmt -check -recursive
terraform -chdir=infra validate
terraform -chdir=infra test
```

The GitHub Actions workflow runs those checks on pushes and pull requests. It uses read-only repository access and has no AWS deployment step.

## Deploy to an AWS sandbox

You need Terraform, AWS CLI v2, and a signed-in sandbox profile authorized to provision IAM, Lambda, EventBridge, and CloudWatch Logs. The demo uses `s3:ListAllMyBuckets` for its preflight, plus permissions to create the lab bucket and read its versioning and public access settings. The optional managed trail also needs CloudTrail and S3 audit-bucket provisioning permissions.

Set `AWS_PROFILE` to your local profile if you use one, then confirm which account you are signed into:

```bash
aws sts get-caller-identity --query Account --output text
cp infra/terraform.tfvars.example infra/terraform.tfvars
```

Edit `infra/terraform.tfvars` with your sandbox account ID, region, and a fresh globally unique `versioning-lab-…` bucket name. The AWS provider rejects a login to any other account. Pick a name you have never used and create the bucket only after the EventBridge rule is in place.

- **Reuse a trail** with `create_trail = false` if an existing trail is actively logging write management events in the selected region. Check **CloudTrail → Trails** for status, region coverage, and event selectors. Event history alone does not supply the EventBridge rule.
- **Create a trail** with `create_trail = true` if the sandbox lacks suitable coverage. Terraform provisions a single-region, write-only management trail and a separate private audit bucket. Additional management-event copies and storage can incur charges. [CloudTrail and EventBridge](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-service-event-cloudtrail.html) · [CloudTrail pricing](https://aws.amazon.com/cloudtrail/pricing/)

```bash
terraform -chdir=infra init -lockfile=readonly
terraform -chdir=infra plan -out=lab.tfplan
terraform -chdir=infra apply lab.tfplan
```

If you created a trail, confirm it is logging and allow time for its first event-file delivery before creating the test bucket. In the live lab, Event history showed the first create call while the new trail had yet to deliver event files. A fresh run succeeded after event-file delivery began. Let the EventBridge rule and permissions propagate after deployment or an allowlist update. [CloudTrail event history](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/view-cloudtrail-events.html) · [Live run report](docs/demo-report.md)

## Run the live demo

```bash
bash scripts/demo.sh
```

The script checks the signed-in account and that it does not already own the configured bucket, creates the empty bucket, verifies Block Public Access, then waits up to five minutes for S3 to report `Enabled`. On timeout, inspect the event path before retrying. The script deliberately refuses to recreate an existing bucket.

Collect your evidence in this order:

1. Find the matching `CreateBucket` record in **CloudTrail → Event history** in the deployment region. Note its UTC timestamp and event ID.
2. In **CloudWatch → Log groups**, open the group shown by `terraform -chdir=infra output -raw log_group`. Find `enabled_versioning` with the same event ID and `previous_status` of `Unversioned`.
3. Save the final status from the demo script, or query S3 directly using `aws s3api get-bucket-versioning` with the lab bucket, region, and `--expected-bucket-owner`.
4. Paste a local copy of [`tests/fixtures/create-bucket.json`](tests/fixtures/create-bucket.json) into the Lambda test console after replacing the fixture's top-level account and region and its `detail.requestParameters.bucketName` with your deployed values. Once versioning is enabled, invoking that event should return `already_enabled`. Keep the fixture's synthetic ID so it is distinguishable from live evidence.
5. In EventBridge Sandbox, use the rule from `terraform -chdir=infra output -raw event_pattern`. Test the configured event, then test two variations with a different bucket name and with `detail.errorCode` set to `AccessDenied`. Only the original should match. [EventBridge pattern testing](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-event-patterns.html)

If versioning never becomes enabled, check the chain in order. Confirm the CloudTrail event is present and that the active trail captures write management events in that region. Check matched rules and failed invocations in EventBridge. Then inspect Lambda logs for an S3 access error or a region, account, or bucket mismatch. S3 sends events to CloudTrail on a best-effort basis, so a time-out alone does not establish where delivery failed. [S3 events in EventBridge](https://docs.aws.amazon.com/eventbridge/latest/ref/events-ref-s3.html)

## Design and scope

- EventBridge routes only successful `CreateBucket` events on the default bus. The remediation calls `PutBucketVersioning`, which cannot match this pattern.
- The Lambda independently checks scope and uses `ExpectedBucketOwner` on both S3 calls. The execution role grants versioning access to a single bucket and log writes to one log group. The EventBridge invocation grant names one rule ARN.
- A replay after a successful write returns `already_enabled`. Concurrent invocations could repeat the same `Enabled` write if they read the old state together. API errors surface as Lambda failures and never produce a success record.
- The lab enforces a creation baseline with one allowlisted bucket. It has no scheduled reconciliation, cross-account monitoring, or ongoing check for later versioning changes. A quick CLI status check confirms the setting. Object writes can require a separate propagation window. Keep the demo bucket empty. [S3 versioning API](https://docs.aws.amazon.com/AmazonS3/latest/API/API_PutBucketVersioning.html)

## Clean up

Save your sanitized evidence before teardown. In S3, verify the exact current demo bucket name using `terraform -chdir=infra output -raw lab_bucket`, then delete that empty bucket. Also check for any earlier empty demo buckets you recorded when changing the allowlist for a retry. Demo buckets are outside Terraform state.

If this stack created a trail, use `terraform -chdir=infra output` to identify its trail and audit bucket. Stop logging for that exact lab trail in CloudTrail, then empty its audit bucket after exporting any records you need. Terraform does not force-delete audit data. Leave pre-existing trails and their storage alone.

```bash
terraform -chdir=infra plan -destroy -out=cleanup.tfplan
terraform -chdir=infra apply cleanup.tfplan
```

## Portfolio write-up

Use the [live demo report](docs/demo-report.md) as a model for recording observed results and choosing a résumé bullet. Keep the provider lock file, tests, and synthetic fixtures in Git. Keep plans, state, local variables, credentials, and raw evidence out of the repository. The `evidence/` directory is ignored for local working copies.
