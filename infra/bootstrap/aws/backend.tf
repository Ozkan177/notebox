# Remote state for this stack (created by the first local apply, see backend.tf.example).
terraform {
  backend "s3" {
    bucket       = "notebox-tfstate-279160393084"
    key          = "bootstrap/aws/terraform.tfstate"
    region       = "eu-north-1"
    encrypt      = true
    use_lockfile = true
  }
}
