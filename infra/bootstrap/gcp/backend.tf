# Copy to backend.tf after the first apply, then run: terraform init -migrate-state
terraform {
  backend "gcs" {
    bucket = "notebox-tfstate-notebox-516612"
    prefix = "bootstrap/gcp"
  }
}
