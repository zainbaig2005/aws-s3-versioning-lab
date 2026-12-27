#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
infra="$root/infra"
expected_account=$(terraform -chdir="$infra" output -raw aws_account_id)
region=$(terraform -chdir="$infra" output -raw aws_region)
bucket=$(terraform -chdir="$infra" output -raw lab_bucket)
log_group=$(terraform -chdir="$infra" output -raw log_group)
aws_cli=(aws --no-cli-pager --region "$region")

active_account=$("${aws_cli[@]}" sts get-caller-identity --query Account --output text)
if [[ "$active_account" != "$expected_account" ]]; then
  printf 'AWS CLI account %s differs from the deployed sandbox account %s.\n' \
    "$active_account" "$expected_account" >&2
  exit 1
fi
if [[ ! "$bucket" =~ ^versioning-lab-[a-z0-9]([a-z0-9-]{0,46}[a-z0-9])?$ ]]; then
  printf 'Unexpected lab bucket name: %s\n' "$bucket" >&2
  exit 1
fi

# In us-east-1, a repeat CreateBucket on an owned bucket can reset its ACLs.
bucket_exists=$("${aws_cli[@]}" s3api list-buckets \
  --query "contains(Buckets[].Name, '$bucket')" --output json)
if [[ "$bucket_exists" != false ]]; then
  printf 'Bucket %s is already present or its absence could not be confirmed.\n' "$bucket" >&2
  exit 1
fi

create_args=(s3api create-bucket --bucket "$bucket")
if [[ "$region" != us-east-1 ]]; then
  create_args+=(--create-bucket-configuration "LocationConstraint=$region")
fi

printf 'Creating empty lab bucket %s in %s.\n' "$bucket" "$region"
"${aws_cli[@]}" "${create_args[@]}"
public_access_block=$("${aws_cli[@]}" s3api get-public-access-block \
  --bucket "$bucket" --expected-bucket-owner "$expected_account" \
  --query 'PublicAccessBlockConfiguration | BlockPublicAcls && IgnorePublicAcls && BlockPublicPolicy && RestrictPublicBuckets' \
  --output json)
if [[ "$public_access_block" != true ]]; then
  printf 'Could not verify all four public access blocks on %s.\n' "$bucket" >&2
  exit 1
fi

deadline=$((SECONDS + 300))
while (( SECONDS < deadline )); do
  status=$("${aws_cli[@]}" s3api get-bucket-versioning --bucket "$bucket" \
    --expected-bucket-owner "$expected_account" --query Status --output text)
  if [[ "$status" == Enabled ]]; then
    printf 'S3 independently reports versioning Enabled for %s.\n' "$bucket"
    printf 'Correlate the CreateBucket event with the remediation in %s.\n' "$log_group"
    exit 0
  fi
  sleep 10
done

printf 'Timed out waiting for versioning. Check CloudTrail, EventBridge, and %s.\n' "$log_group" >&2
exit 1
