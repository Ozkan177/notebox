data "aws_caller_identity" "current" {}

locals {
  account_id     = data.aws_caller_identity.current.account_id
  web_bucket     = "notebox-web-${local.account_id}"
  uploads_bucket = "notebox-uploads-${local.account_id}"

  # AWS managed CloudFront cache policy "CachingOptimized".
  caching_optimized_policy_id = "658327ea-f89d-4fab-a63d-7e88639e58f6"
}

# ---------------------------------------------------------------------------
# Web front end: private S3 bucket served only through CloudFront (OAC)
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "web" {
  bucket        = local.web_bucket
  force_destroy = true # only build output lives here; lets terraform destroy clean up after the demo
}

resource "aws_s3_bucket_ownership_controls" "web" {
  bucket = aws_s3_bucket.web.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "web" {
  bucket = aws_s3_bucket.web.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "web" {
  bucket = aws_s3_bucket.web.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_cloudfront_origin_access_control" "web" {
  name                              = "notebox-web"
  description                       = "CloudFront access to the private NoteBox web bucket"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "web" {
  enabled             = true
  comment             = "NoteBox web front end"
  default_root_object = "index.html"
  price_class         = "PriceClass_100" # North America + Europe edges only, cheapest
  http_version        = "http2and3"

  origin {
    origin_id                = "web-s3"
    domain_name              = aws_s3_bucket.web.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.web.id
  }

  default_cache_behavior {
    target_origin_id       = "web-s3"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    cache_policy_id        = local.caching_optimized_policy_id
  }

  # Single-page app: unknown paths fall back to index.html.
  custom_error_response {
    error_code            = 403
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 0
  }

  custom_error_response {
    error_code            = 404
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 0
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }
}

data "aws_iam_policy_document" "web_bucket" {
  statement {
    sid       = "AllowCloudFrontRead"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.web.arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.web.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "web" {
  bucket = aws_s3_bucket.web.id
  policy = data.aws_iam_policy_document.web_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.web]
}

# ---------------------------------------------------------------------------
# Uploads: private S3 bucket for PDFs (uploads/) and Lambda results (processed/)
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "uploads" {
  bucket        = local.uploads_bucket
  force_destroy = true # demo data only
}

resource "aws_s3_bucket_ownership_controls" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# The browser POSTs directly to S3 with a presigned POST and downloads with a presigned GET.
resource "aws_s3_bucket_cors_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  cors_rule {
    allowed_methods = ["POST", "GET"]
    allowed_origins = [
      "https://${aws_cloudfront_distribution.web.domain_name}",
      var.local_dev_origin,
    ]
    allowed_headers = ["*"]
    expose_headers  = ["ETag"]
    max_age_seconds = 600
  }
}

# ---------------------------------------------------------------------------
# GCP -> AWS: Cloud Run assumes this role with its Google ID token (no AWS keys)
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "gcp_uploader_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    # Built-in Google federation; no OIDC provider resource is needed for accounts.google.com.
    principals {
      type        = "Federated"
      identifiers = ["accounts.google.com"]
    }

    # oaud = the token's aud claim, sub = the service account's unique ID.
    condition {
      test     = "StringEquals"
      variable = "accounts.google.com:oaud"
      values   = [var.gcp_token_audience]
    }

    condition {
      test     = "StringEquals"
      variable = "accounts.google.com:sub"
      values   = [var.gcp_api_service_account_unique_id]
    }
  }
}

resource "aws_iam_role" "gcp_uploader" {
  name                 = "notebox-gcp-uploader"
  description          = "Assumed by the notebox-api Cloud Run service account to sign S3 upload/download URLs."
  assume_role_policy   = data.aws_iam_policy_document.gcp_uploader_trust.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "gcp_uploader" {
  statement {
    sid       = "PresignUploadsOnly"
    actions   = ["s3:PutObject", "s3:GetObject"]
    resources = ["${aws_s3_bucket.uploads.arn}/uploads/*"]
  }
}

resource "aws_iam_role_policy" "gcp_uploader" {
  name   = "notebox-gcp-uploader"
  role   = aws_iam_role.gcp_uploader.id
  policy = data.aws_iam_policy_document.gcp_uploader.json
}
