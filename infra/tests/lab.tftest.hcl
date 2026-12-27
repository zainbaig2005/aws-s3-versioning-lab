mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
}

variables {
  aws_account_id = "111122223333"
  aws_region     = "us-east-1"
  lab_bucket     = "versioning-lab-example-1234"
}

run "scopes_detection_and_permissions" {
  command = plan

  assert {
    condition = aws_cloudwatch_event_rule.create_bucket.event_bus_name == "default" && jsondecode(output.event_pattern) == jsondecode(jsonencode({
      source        = ["aws.s3"]
      "detail-type" = ["AWS API Call via CloudTrail"]
      account       = [var.aws_account_id]
      region        = [var.aws_region]
      detail = {
        eventSource       = ["s3.amazonaws.com"]
        eventName         = ["CreateBucket"]
        errorCode         = [{ exists = false }]
        requestParameters = { bucketName = [var.lab_bucket] }
      }
    }))
    error_message = "The rule must match only successful CreateBucket calls for the lab bucket, region, and account."
  }

  assert {
    condition = alltrue([
      for statement in jsondecode(aws_iam_role_policy.remediator.policy).Statement :
      statement.Sid == "ManageLabBucketVersioning" ? (
        statement.Resource == "arn:aws:s3:::${var.lab_bucket}" &&
        toset(statement.Action) == toset(["s3:GetBucketVersioning", "s3:PutBucketVersioning"])
        ) : (
        statement.Sid == "WriteFunctionLogs" &&
        statement.Resource == "arn:aws:logs:${var.aws_region}:${var.aws_account_id}:log-group:${output.log_group}:log-stream:*" &&
        toset(statement.Action) == toset(["logs:CreateLogStream", "logs:PutLogEvents"])
      )
    ]) && length(jsondecode(aws_iam_role_policy.remediator.policy).Statement) == 2
    error_message = "The role must be scoped to versioning on one bucket and this function's log streams."
  }

  assert {
    condition     = length(aws_cloudtrail.lab) == 0 && length(aws_s3_bucket.audit) == 0
    error_message = "Default mode must reuse the sandbox's existing CloudTrail trail."
  }
}

run "can_provision_a_dedicated_trail" {
  command = plan

  variables {
    create_trail = true
  }

  assert {
    condition = alltrue([
      aws_cloudtrail.lab[0].enable_logging,
      aws_cloudtrail.lab[0].enable_log_file_validation,
      one(aws_cloudtrail.lab[0].event_selector).include_management_events,
      one(aws_cloudtrail.lab[0].event_selector).read_write_type == "WriteOnly",
      length(one(aws_cloudtrail.lab[0].event_selector).data_resource) == 0,
      aws_s3_bucket_public_access_block.audit[0].block_public_acls,
      aws_s3_bucket_public_access_block.audit[0].block_public_policy,
      aws_s3_bucket_public_access_block.audit[0].ignore_public_acls,
      aws_s3_bucket_public_access_block.audit[0].restrict_public_buckets,
      !aws_s3_bucket.audit[0].force_destroy,
    ])
    error_message = "The opt-in trail must write management events to a private audit bucket with explicit cleanup."
  }
}
