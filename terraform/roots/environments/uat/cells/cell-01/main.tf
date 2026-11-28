data "terraform_remote_state" "foundation" {
  backend = "gcs"
  config  = { bucket = var.state_bucket_name, prefix = "terraform/roots/environments/uat/foundation" }
}
data "terraform_remote_state" "network" {
  backend = "gcs"
  config  = { bucket = var.state_bucket_name, prefix = "terraform/roots/networking/shared-vpc" }
}
provider "google" { project = data.terraform_remote_state.foundation.outputs.project_id }
provider "google-beta" { project = data.terraform_remote_state.foundation.outputs.project_id }

module "cluster" {
  source                    = "../../../../../modules/gke-standard"
  project_id                = data.terraform_remote_state.foundation.outputs.project_id
  name                      = "uat-cell-01"
  region                    = var.region
  network                   = data.terraform_remote_state.network.outputs.network_id
  subnetwork                = data.terraform_remote_state.network.outputs.subnets.uat.self_link
  network_project_id        = data.terraform_remote_state.network.outputs.subnets.uat.project
  subnetwork_name           = data.terraform_remote_state.network.outputs.subnets.uat.name
  pods_range_name           = data.terraform_remote_state.network.outputs.subnets.uat.pods_range_name
  services_range_name       = data.terraform_remote_state.network.outputs.subnets.uat.services_range_name
  bootstrap_service_account = data.terraform_remote_state.foundation.outputs.runtime_service_accounts.gke-bootstrap
  external_dns_identity = {
    project_id            = data.terraform_remote_state.foundation.outputs.gitops_identity_interface.platform_project_id
    service_account_email = data.terraform_remote_state.foundation.outputs.gitops_identity_interface.external_dns_service_account_email
  }
  master_ipv4_cidr_block     = var.master_ipv4_cidr_block
  master_authorized_networks = var.master_authorized_networks
  labels                     = { environment = "uat", ring = "ring-01", cell = "cell-01" }
}
