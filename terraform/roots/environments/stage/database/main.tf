data "terraform_remote_state" "foundation" {
  backend = "gcs"
  config  = { bucket = var.state_bucket_name, prefix = "terraform/roots/environments/stage/foundation" }
}
data "terraform_remote_state" "network" {
  backend = "gcs"
  config  = { bucket = var.state_bucket_name, prefix = "terraform/roots/networking/shared-vpc" }
}
provider "google" { project = data.terraform_remote_state.foundation.outputs.project_id }

module "postgresql" {
  source                = "../../../../modules/postgresql-stateful-mig"
  project_id            = data.terraform_remote_state.foundation.outputs.project_id
  name                  = "stage-postgresql"
  region                = var.region
  zones                 = var.zones
  network               = data.terraform_remote_state.network.outputs.network_id
  subnetwork            = data.terraform_remote_state.network.outputs.subnets.stage.self_link
  machine_type          = var.machine_type
  image_self_link       = var.postgres_image_self_link
  service_account_email = data.terraform_remote_state.foundation.outputs.runtime_service_accounts.postgresql
  labels                = { environment = "stage" }
}

check "postgresql_firewall_target" {
  assert {
    condition     = module.postgresql.mig_interface.network_target_tag == data.terraform_remote_state.network.outputs.database_network_inputs.stage.postgresql_target_tag
    error_message = "The stage PostgreSQL MIG tag must match the Shared VPC firewall target tag."
  }
}
