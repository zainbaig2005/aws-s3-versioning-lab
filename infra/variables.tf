variable "aws_account_id" {
  description = "ID of the AWS sandbox account allowed to receive this deployment."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "Set aws_account_id to a 12-digit AWS account ID."
  }
}

variable "aws_region" {
  description = "Region for EventBridge, Lambda, CloudWatch Logs, and the lab bucket."
  type        = string
  default     = "us-east-1"
}

variable "lab_bucket" {
  description = "Globally unique name for the private, empty bucket created during the demo."
  type        = string

  validation {
    condition     = can(regex("^versioning-lab-[a-z0-9]([a-z0-9-]{0,46}[a-z0-9])?$", var.lab_bucket))
    error_message = "Use versioning-lab- followed by a unique lowercase alphanumeric or hyphenated suffix of up to 48 characters."
  }
}

variable "create_trail" {
  description = "Create a dedicated CloudTrail trail when the sandbox has no suitable active write-management trail."
  type        = bool
  default     = false
}
