data "aws_partition" "current" {}

locals {
  partition      = data.aws_partition.current.partition
  function_name  = "s3-versioning-lab-${var.aws_region}"
  lab_bucket_arn = "arn:${local.partition}:s3:::${var.lab_bucket}"
  log_stream_arn = "arn:${local.partition}:logs:${var.aws_region}:${var.aws_account_id}:log-group:${aws_cloudwatch_log_group.remediator.name}:log-stream:*"
}

data "archive_file" "remediator" {
  type        = "zip"
  source_file = "${path.module}/../src/lambda_function.py"
  output_path = "${path.module}/lambda.zip"
}

resource "aws_cloudwatch_log_group" "remediator" {
  name              = "/aws/lambda/${local.function_name}"
  retention_in_days = 7
}

resource "aws_iam_role" "remediator" {
  name = local.function_name
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "remediator" {
  name = "remediate-lab-bucket"
  role = aws_iam_role.remediator.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ManageLabBucketVersioning"
        Effect   = "Allow"
        Action   = ["s3:GetBucketVersioning", "s3:PutBucketVersioning"]
        Resource = local.lab_bucket_arn
      },
      {
        Sid      = "WriteFunctionLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = local.log_stream_arn
      }
    ]
  })
}

resource "aws_lambda_function" "remediator" {
  function_name    = local.function_name
  role             = aws_iam_role.remediator.arn
  runtime          = "python3.13"
  handler          = "lambda_function.lambda_handler"
  filename         = data.archive_file.remediator.output_path
  source_code_hash = data.archive_file.remediator.output_base64sha256
  timeout          = 20

  environment {
    variables = {
      LAB_BUCKET     = var.lab_bucket
      LAB_ACCOUNT_ID = var.aws_account_id
    }
  }

  depends_on = [aws_iam_role_policy.remediator]
}

resource "aws_cloudwatch_event_rule" "create_bucket" {
  name           = local.function_name
  description    = "Successful creation of the allowlisted S3 demonstration bucket"
  event_bus_name = "default"

  event_pattern = jsonencode({
    source        = ["aws.s3"]
    "detail-type" = ["AWS API Call via CloudTrail"]
    account       = [var.aws_account_id]
    region        = [var.aws_region]
    detail = {
      eventSource = ["s3.amazonaws.com"]
      eventName   = ["CreateBucket"]
      errorCode   = [{ exists = false }]
      requestParameters = {
        bucketName = [var.lab_bucket]
      }
    }
  })
}

resource "aws_lambda_permission" "eventbridge" {
  statement_id  = "AllowLabEventBridgeRule"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.remediator.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.create_bucket.arn
}

resource "aws_cloudwatch_event_target" "remediator" {
  rule           = aws_cloudwatch_event_rule.create_bucket.name
  event_bus_name = "default"
  target_id      = "remediate-versioning"
  arn            = aws_lambda_function.remediator.arn

  depends_on = [aws_lambda_permission.eventbridge, aws_cloudtrail.lab]
}
