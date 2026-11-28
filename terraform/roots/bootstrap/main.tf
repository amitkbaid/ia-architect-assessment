resource "google_folder" "platform" {
  display_name        = "Platform"
  parent              = "organizations/${var.organization_id}"
  deletion_protection = true
}

module "platform_project" {
  source  = "terraform-google-modules/project-factory/google"
  version = "18.4.0"

  name                    = var.platform_project_name
  project_id              = var.platform_project_id
  org_id                  = var.organization_id
  folder_id               = google_folder.platform.folder_id
  billing_account         = var.billing_account
  activate_apis           = ["iam.googleapis.com", "storage.googleapis.com", "serviceusage.googleapis.com"]
  default_service_account = "deprivilege"
  deletion_policy         = "PREVENT"
}

resource "google_storage_bucket" "terraform_state" {
  project                     = module.platform_project.project_id
  name                        = var.state_bucket_name
  location                    = var.state_bucket_location
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  versioning { enabled = true }

  lifecycle_rule {
    condition { num_newer_versions = 30 }
    action { type = "Delete" }
  }
}

resource "google_storage_bucket_iam_member" "terraform_state" {
  bucket = google_storage_bucket.terraform_state.name
  role   = "roles/storage.objectAdmin"
  member = var.terraform_principal
}
