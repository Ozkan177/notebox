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

variable "github_owner_id" {
  description = "Numeric ID of the repository owner (gh api users/Ozkan177 --jq .id), part of GitHub's immutable OIDC sub claim."
  type        = string
  default     = "167239510"
}

variable "github_repository_id" {
  description = "Numeric ID of the repository (gh api repos/Ozkan177/notebox --jq .id), part of GitHub's immutable OIDC sub claim."
  type        = string
  default     = "1482121476"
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
