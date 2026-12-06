# Non-secret values live here as defaults so CI and laptops apply the same thing.
# Values filled in later (AWS account, Entra IDs, CloudFront domain) are updated through a PR.

variable "project_id" {
  type    = string
  default = "notebox-516612"
}

variable "region" {
  type    = string
  default = "us-central1"
}

variable "state_bucket" {
  description = "Terraform state bucket created by infra/bootstrap/gcp."
  type        = string
  default     = "notebox-tfstate-notebox-516612"
}

variable "state_readers" {
  description = "Extra principals (e.g. user:someone@gmail.com) that may read Terraform state, used by the AWS stack's terraform_remote_state."
  type        = set(string)
  default     = []
}

variable "aws_account_id" {
  description = "AWS account ID (from İkbal)."
  type        = string
  default     = "279160393084"
}

variable "aws_region" {
  type    = string
  default = "eu-north-1"
}

variable "entra_tenant_id" {
  description = "Entra tenant (directory) ID."
  type        = string
  default     = "8373201c-b53f-4f69-9404-48f5cc68945b"
}

variable "entra_client_id" {
  description = "Entra app (client) ID, output of infra/entra."
  type        = string
  default     = "3503af23-c1cb-4d42-b501-2132293caf76"
}

variable "cloudfront_domain" {
  description = "CloudFront domain without scheme (from İkbal)."
  type        = string
  default     = "d1isej2f66ltvd.cloudfront.net"
}
