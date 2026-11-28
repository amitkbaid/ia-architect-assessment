data "terraform_remote_state" "bootstrap" {
  backend = "gcs"
  config = {
    bucket = var.state_bucket_name
    prefix = "terraform/roots/bootstrap"
  }
}

resource "google_folder" "platform" {
  for_each            = var.folder_names
  display_name        = each.value
  parent              = "organizations/${var.organization_id}"
  deletion_protection = true
}
