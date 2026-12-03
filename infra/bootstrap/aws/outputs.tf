# GitHub variable AWS_ACCOUNT_ID
output "account_id" {
  value = local.account_id
}

# GitHub variable AWS_REGION
output "region" {
  value = var.region
}

output "state_bucket" {
  value = aws_s3_bucket.tfstate.bucket
}

# GitHub variable AWS_CI_ROLE_ARN
output "ci_role_arn" {
  value = aws_iam_role.ci.arn
}
