module "project" {
  source  = "terraform-google-modules/project-factory/google"
  version = "18.4.0"

  name                        = var.name
  project_id                  = var.project_id
  folder_id                   = var.folder_id
  billing_account             = var.billing_account
  activate_apis               = var.activate_apis
  svpc_host_project_id        = var.shared_vpc_host_project_id
  labels                      = var.labels
  default_service_account     = "deprivilege"
  disable_services_on_destroy = false
  deletion_policy             = "PREVENT"
}
