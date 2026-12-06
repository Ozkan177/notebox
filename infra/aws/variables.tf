# Non-secret values live here as defaults so CI and laptops apply the same thing.
# Values that come from the GCP side are taken from the contract table in CLAUDE.md.

variable "region" {
  description = "AWS region (the account's home region; other regions are denied)."
  type        = string
  default     = "eu-north-1"
}

variable "gcp_api_service_account_unique_id" {
  description = "Unique ID of the notebox-api Cloud Run service account (output api_service_account_unique_id of infra/gcp)."
  type        = string
  default     = "112188711984406241192"
}

variable "gcp_token_audience" {
  description = "Audience Cloud Run requests for its Google ID token before calling sts:AssumeRoleWithWebIdentity."
  type        = string
  default     = "notebox-aws"
}

variable "local_dev_origin" {
  description = "Vite dev server origin, allowed by the uploads bucket CORS rule."
  type        = string
  default     = "http://localhost:5173"
}

variable "api_url" {
  description = "Cloud Run API base URL; the Lambda posts its signed callback to <api_url>/internal/processed."
  type        = string
  default     = "https://notebox-api-qnvglmdz2a-uc.a.run.app"
}
