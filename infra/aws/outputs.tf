# Contract table + Entra redirect URI + GCP CORS (send to Özkan)
output "cloudfront_domain" {
  value = aws_cloudfront_distribution.web.domain_name
}

# GitHub variable CLOUDFRONT_DISTRIBUTION_ID
output "cloudfront_distribution_id" {
  value = aws_cloudfront_distribution.web.id
}

# GitHub variable WEB_BUCKET
output "web_bucket" {
  value = aws_s3_bucket.web.bucket
}

output "uploads_bucket" {
  value = aws_s3_bucket.uploads.bucket
}

output "gcp_uploader_role_arn" {
  value = aws_iam_role.gcp_uploader.arn
}

output "pdf_processor_function" {
  value = aws_lambda_function.pdf_processor.function_name
}

output "callback_secret_id" {
  value = aws_secretsmanager_secret.callback_key.name
}
