data "terraform_remote_state" "foundation" {
  backend = "gcs"
  config  = { bucket = var.state_bucket_name, prefix = "terraform/roots/platform/foundation" }
}

provider "google" { project = data.terraform_remote_state.foundation.outputs.project_id }
provider "google-beta" { project = data.terraform_remote_state.foundation.outputs.project_id }

module "cluster" {
  source                     = "../../../modules/gke-standard"
  project_id                 = data.terraform_remote_state.foundation.outputs.project_id
  name                       = "platform-gke"
  region                     = var.region
  network                    = data.terraform_remote_state.foundation.outputs.network_id
  subnetwork                 = data.terraform_remote_state.foundation.outputs.platform_subnet.self_link
  network_project_id         = data.terraform_remote_state.foundation.outputs.platform_subnet.project
  subnetwork_name            = data.terraform_remote_state.foundation.outputs.platform_subnet.name
  pods_range_name            = data.terraform_remote_state.foundation.outputs.platform_subnet.pods_range_name
  services_range_name        = data.terraform_remote_state.foundation.outputs.platform_subnet.services_range_name
  bootstrap_service_account  = data.terraform_remote_state.foundation.outputs.controller_service_accounts.gke-bootstrap
  master_ipv4_cidr_block     = var.master_ipv4_cidr_block
  master_authorized_networks = var.master_authorized_networks
  labels                     = { environment = "platform", cell = "platform" }
}
