terraform {
  backend "s3" {
    bucket       = "projectx-tfstate-066282757289"
    key          = "projectx/terraform.tfstate"
    region       = "eu-central-1"
    encrypt      = true
    use_lockfile = true
  }
}
