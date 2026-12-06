# ---------------------------------------------------------------------------
# Secrets Manager: HMAC key for the Lambda -> API callback.
# Terraform creates only the empty secret; the value is put by hand
# (aws secretsmanager put-secret-value) and never appears in code or state.
# ---------------------------------------------------------------------------
resource "aws_secretsmanager_secret" "callback_key" {
  name                    = "notebox/callback-key"
  description             = "HMAC-SHA256 key shared with the NoteBox API on Cloud Run (same value as notebox-callback-key in Google Secret Manager)."
  recovery_window_in_days = 0 # allow terraform destroy / re-create right after the demo
}

# ---------------------------------------------------------------------------
# Lambda package: functions/pdf_processor/build.sh fills build/ (handler + pypdf)
# ---------------------------------------------------------------------------
data "archive_file" "pdf_processor" {
  type        = "zip"
  source_dir  = "${path.module}/../../functions/pdf_processor/build"
  output_path = "${path.module}/.build/pdf_processor.zip"
}

data "aws_iam_policy_document" "lambda_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "pdf_processor" {
  name               = "notebox-pdf-processor"
  description        = "Execution role of the NoteBox PDF processor Lambda."
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

resource "aws_cloudwatch_log_group" "pdf_processor" {
  name              = "/aws/lambda/notebox-pdf-processor"
  retention_in_days = 7
}

data "aws_iam_policy_document" "pdf_processor" {
  statement {
    sid       = "ReadUploads"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.uploads.arn}/uploads/*"]
  }

  statement {
    sid       = "WriteResults"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.uploads.arn}/processed/*"]
  }

  statement {
    sid       = "ReadCallbackKey"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.callback_key.arn]
  }

  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.pdf_processor.arn}:*"]
  }
}

resource "aws_iam_role_policy" "pdf_processor" {
  name   = "notebox-pdf-processor"
  role   = aws_iam_role.pdf_processor.id
  policy = data.aws_iam_policy_document.pdf_processor.json
}

resource "aws_lambda_function" "pdf_processor" {
  function_name    = "notebox-pdf-processor"
  description      = "Extracts page count, size and a preview from uploaded PDFs and notifies the API on Cloud Run."
  role             = aws_iam_role.pdf_processor.arn
  runtime          = "python3.12"
  handler          = "handler.lambda_handler"
  filename         = data.archive_file.pdf_processor.output_path
  source_code_hash = data.archive_file.pdf_processor.output_base64sha256
  architectures    = ["arm64"] # cheaper per GB-second; pypdf is pure Python
  timeout          = 30
  memory_size      = 256

  environment {
    variables = {
      API_URL   = var.api_url
      SECRET_ID = aws_secretsmanager_secret.callback_key.name
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.pdf_processor,
    aws_iam_role_policy.pdf_processor,
  ]
}

# ---------------------------------------------------------------------------
# Event trigger: S3 ObjectCreated on uploads/*.pdf (not an HTTP call)
# ---------------------------------------------------------------------------
resource "aws_lambda_permission" "uploads_bucket" {
  statement_id   = "AllowS3Invoke"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.pdf_processor.function_name
  principal      = "s3.amazonaws.com"
  source_arn     = aws_s3_bucket.uploads.arn
  source_account = local.account_id
}

resource "aws_s3_bucket_notification" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.pdf_processor.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "uploads/"
    filter_suffix       = ".pdf"
  }

  depends_on = [aws_lambda_permission.uploads_bucket]
}
