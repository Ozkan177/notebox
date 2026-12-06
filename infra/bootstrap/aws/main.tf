data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id

  # Repositories created after 15 July 2026 get GitHub's immutable sub claim
  # (repo:<owner>@<owner-id>/<repo>@<repo-id>:...). Both formats are accepted,
  # but only for pull requests and the main branch of this repository.
  github_owner = split("/", var.github_repository)[0]
  github_repo  = split("/", var.github_repository)[1]
  github_sub_prefixes = [
    "repo:${var.github_repository}",
    "repo:${local.github_owner}@${var.github_owner_id}/${local.github_repo}@${var.github_repository_id}",
  ]
  github_subjects = flatten([
    for prefix in local.github_sub_prefixes : ["${prefix}:pull_request", "${prefix}:ref:refs/heads/main"]
  ])
}

# ---------------------------------------------------------------------------
# Terraform state bucket (shared by bootstrap/aws and aws stacks)
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "tfstate" {
  bucket        = "notebox-tfstate-${local.account_id}"
  force_destroy = false
}

resource "aws_s3_bucket_ownership_controls" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Keep the last 10 non-current state versions only.
resource "aws_s3_bucket_lifecycle_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    id     = "expire-old-state-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days           = 30
      newer_noncurrent_versions = 10
    }
  }

  depends_on = [aws_s3_bucket_versioning.tfstate]
}

# ---------------------------------------------------------------------------
# GitHub Actions -> AWS (OIDC, no access keys)
# ---------------------------------------------------------------------------
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_policy_document" "ci_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.github_subjects
    }
  }
}

resource "aws_iam_role" "ci" {
  name                 = "notebox-github-ci"
  description          = "Assumed by GitHub Actions in ${var.github_repository} to plan and apply infra/aws."
  assume_role_policy   = data.aws_iam_policy_document.ci_trust.json
  max_session_duration = 3600
}

# Permissions are scoped to notebox-* resources where the service allows it.
# CloudFront and a few read-only list calls do not support resource-level scoping.
data "aws_iam_policy_document" "ci" {
  statement {
    sid       = "StateBucket"
    actions   = ["s3:ListBucket", "s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = [aws_s3_bucket.tfstate.arn, "${aws_s3_bucket.tfstate.arn}/*"]
  }

  statement {
    sid     = "AppBuckets"
    actions = ["s3:*"]
    resources = [
      "arn:aws:s3:::notebox-web-${local.account_id}",
      "arn:aws:s3:::notebox-web-${local.account_id}/*",
      "arn:aws:s3:::notebox-uploads-${local.account_id}",
      "arn:aws:s3:::notebox-uploads-${local.account_id}/*",
    ]
  }

  statement {
    sid       = "CloudFront"
    actions   = ["cloudfront:*"]
    resources = ["*"]
  }

  statement {
    sid       = "Lambda"
    actions   = ["lambda:*"]
    resources = ["arn:aws:lambda:${var.region}:${local.account_id}:function:notebox-*"]
  }

  statement {
    sid       = "SecretsManager"
    actions   = ["secretsmanager:*"]
    resources = ["arn:aws:secretsmanager:${var.region}:${local.account_id}:secret:notebox/*"]
  }

  statement {
    sid     = "Logs"
    actions = ["logs:*"]
    resources = [
      "arn:aws:logs:${var.region}:${local.account_id}:log-group:/aws/lambda/notebox-*",
      "arn:aws:logs:${var.region}:${local.account_id}:log-group:/aws/lambda/notebox-*:*",
    ]
  }

  statement {
    sid     = "IamForAppRoles"
    actions = ["iam:*"]
    resources = [
      "arn:aws:iam::${local.account_id}:role/notebox-*",
      "arn:aws:iam::${local.account_id}:policy/notebox-*",
    ]
  }

  statement {
    sid = "ReadOnlyLookups"
    actions = [
      "s3:ListAllMyBuckets",
      "logs:DescribeLogGroups",
      "iam:ListOpenIDConnectProviders",
      "iam:GetOpenIDConnectProvider",
      "lambda:ListFunctions",
      "secretsmanager:ListSecrets",
      "sts:GetCallerIdentity",
    ]
    resources = ["*"]
  }

  # CI must never change its own role, the OIDC trust or the state bucket itself.
  statement {
    sid     = "ProtectBootstrap"
    effect  = "Deny"
    actions = ["iam:*"]
    resources = [
      aws_iam_role.ci.arn,
      aws_iam_openid_connect_provider.github.arn,
    ]
  }

  statement {
    sid       = "ProtectStateBucket"
    effect    = "Deny"
    actions   = ["s3:DeleteBucket", "s3:PutBucketPolicy", "s3:DeleteBucketPolicy", "s3:PutBucketVersioning", "s3:PutLifecycleConfiguration"]
    resources = [aws_s3_bucket.tfstate.arn]
  }
}

resource "aws_iam_role_policy" "ci" {
  name   = "notebox-github-ci"
  role   = aws_iam_role.ci.id
  policy = data.aws_iam_policy_document.ci.json
}

# ---------------------------------------------------------------------------
# Budget alert (USD 5 / month)
# ---------------------------------------------------------------------------
resource "aws_budgets_budget" "monthly" {
  name         = "notebox-monthly"
  budget_type  = "COST"
  limit_amount = var.budget_limit_usd
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_email]
  }
}
