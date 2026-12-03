variable "tenant_id" {
  description = "Entra tenant (directory) ID."
  type        = string
}

variable "cloudfront_domain" {
  description = "CloudFront domain without scheme (from İkbal). Empty until known."
  type        = string
  default     = ""
}
