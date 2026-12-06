variable "region" {
  description = "Default AWS region."
  type        = string
  default     = "eu-north-1"
}

variable "github_repository" {
  description = "GitHub repository (owner/name) allowed to assume the CI role through OIDC."
  type        = string
  default     = "Ozkan177/notebox"
}

variable "budget_limit_usd" {
  description = "Monthly cost budget in USD."
  type        = string
  default     = "5"
}

variable "budget_email" {
  description = "E-mail address that receives budget alerts. Set it in terraform.tfvars (git-ignored)."
  type        = string
}
