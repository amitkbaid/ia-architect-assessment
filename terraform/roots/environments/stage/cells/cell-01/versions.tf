terraform {
  required_version = ">= 1.10.0, < 2.0.0"
  required_providers {
    google      = { source = "hashicorp/google", version = "= 7.39.0" }
    google-beta = { source = "hashicorp/google-beta", version = "= 7.39.0" }
  }
  backend "gcs" { prefix = "terraform/roots/environments/stage/cells/cell-01" }
}
