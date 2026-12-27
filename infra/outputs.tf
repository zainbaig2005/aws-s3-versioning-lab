output "aws_region" {
  value = var.aws_region
}

output "aws_account_id" {
  value = var.aws_account_id
}

output "lab_bucket" {
  value = var.lab_bucket
}

output "event_pattern" {
  value = aws_cloudwatch_event_rule.create_bucket.event_pattern
}

output "function_name" {
  value = aws_lambda_function.remediator.function_name
}

output "log_group" {
  value = aws_cloudwatch_log_group.remediator.name
}

output "managed_trail_name" {
  value = one(aws_cloudtrail.lab[*].name)
}

output "audit_log_bucket" {
  value = one(aws_s3_bucket.audit[*].id)
}
