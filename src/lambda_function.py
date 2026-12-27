"""Enable versioning on a newly created S3 bucket in the lab account."""

import json
import os
from functools import lru_cache


@lru_cache(maxsize=1)
def s3_client():
    # Lambda supplies boto3. Import it on demand so unit tests need no SDK.
    import boto3

    return boto3.client("s3")


def lambda_handler(event, context):
    account = os.environ["LAB_ACCOUNT_ID"]
    bucket = os.environ["LAB_BUCKET"]
    region = os.environ["AWS_REGION"]
    detail = event.get("detail")
    if not isinstance(detail, dict):
        return {"action": "ignored"}

    request_parameters = detail.get("requestParameters")
    if (
        event.get("source") != "aws.s3"
        or event.get("detail-type") != "AWS API Call via CloudTrail"
        or event.get("account") != account
        or event.get("region") != region
        or detail.get("eventSource") != "s3.amazonaws.com"
        or detail.get("eventName") != "CreateBucket"
        or "errorCode" in detail
        or not isinstance(request_parameters, dict)
        or request_parameters.get("bucketName") != bucket
    ):
        return {"action": "ignored"}

    s3 = s3_client()
    request = {"Bucket": bucket, "ExpectedBucketOwner": account}
    previous_status = s3.get_bucket_versioning(**request).get("Status", "Unversioned")
    action = "already_enabled"
    if previous_status != "Enabled":
        s3.put_bucket_versioning(**request, VersioningConfiguration={"Status": "Enabled"})
        action = "enabled_versioning"

    result = {
        "action": action,
        "bucket": bucket,
        "previous_status": previous_status,
        "cloudtrail_event_id": detail.get("eventID"),
        "cloudtrail_event_time": detail.get("eventTime"),
    }
    print(json.dumps(result))
    return result
