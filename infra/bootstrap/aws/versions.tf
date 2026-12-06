terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # First run uses local state (the bucket does not exist yet).
  # After the first apply, copy backend.tf.example to backend.tf and run:
  #   terraform init -migrate-state
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      project = "notebox"
    }
  }
}
