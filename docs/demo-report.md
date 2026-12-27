# Live AWS demo report

**Result:** Automatic detection and remediation passed in `us-east-1` on the second bucket creation. One automatic run was verified.

| Check | Observed result |
| --- | --- |
| Trail and detection rule | A successful CloudTrail `CreateBucket` record matched the deployed EventBridge rule |
| Automatic Lambda invocation | The Lambda log showed `enabled_versioning` and referenced the same CloudTrail event ID |
| Independent S3 check | `GetBucketVersioning` returned `Enabled`; all four Block Public Access settings remained enabled |
| Rule filter checks | EventBridge matched the lab bucket and rejected an unrelated bucket and a failed create call |
| Repeated event | A separate direct replay test returned `already_enabled` after remediation |

## Correlated evidence

| Source | UTC time | Observation |
| --- | --- | --- |
| CloudTrail event history | `2026-12-27T00:51:41Z` | `CreateBucket`, event ID masked as `retry-event-id` |
| CloudWatch Lambda log | `2026-12-27T00:51:57.363Z` | `enabled_versioning`, previous status `Unversioned`, same `retry-event-id` |
| S3 versioning API | After deployment and remediation | `Status: Enabled` |

The event-to-remediation-log interval was **16.4 seconds** for this single automatic run. The interval ends when the Lambda logged a successful versioning API call. It does not measure S3 propagation for object writes or represent a latency guarantee. Account details, bucket names, and event IDs are masked here.

## First attempt and retry

The first bucket creation appeared in CloudTrail event history and its record matched the deployed pattern in a read-only pattern test. The five-minute demo timed out without a Lambda invocation for that event. The dedicated trail's audit bucket had received a digest but no event files at the time of the investigation. The delivery issue was not isolated to a definitive cause.

I invoked the deployed Lambda directly with a minimal copy of the real CloudTrail event. The Lambda enabled versioning on the first bucket, which I confirmed through S3. A repeat invocation returned `already_enabled`. These direct invocations verified remediation and replay behavior separately from automatic delivery.

After the dedicated trail had delivered an event file, I updated the existing EventBridge filter, IAM policy, and Lambda configuration to use a fresh empty bucket. The retry went through the automatic route without a direct Lambda invocation.

## Teardown

After the evidence was recorded, Terraform destroyed all 11 managed resources. Both empty demo buckets were deleted separately. AWS inventory checks found none of the lab's three buckets, trail, EventBridge rule, Lambda, log group, or IAM role, and Terraform state was empty.

## Résumé wording

**AWS S3 Versioning Detection & Remediation Lab** | Terraform, Python, AWS

- Deployed an event-driven AWS control using Terraform, CloudTrail, EventBridge, and Python Lambda to enforce S3 Versioning with bucket-scoped IAM permissions.
- Verified automatic remediation in a live AWS sandbox by correlating CloudTrail and CloudWatch event IDs, independently confirming the final S3 setting, and testing duplicate-event handling and rule exclusions.

For an interview, explain the difference between Event History and an active trail, then show the three records that established the automatic retry worked. Keep raw logs, plans, state, and account-specific values out of the public repo.
