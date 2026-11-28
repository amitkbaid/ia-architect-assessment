data "terraform_remote_state" "organization" {
  backend = "gcs"
  config  = { bucket = var.state_bucket_name, prefix = "terraform/roots/organization" }
}
data "terraform_remote_state" "network" {
  backend = "gcs"
  config  = { bucket = var.state_bucket_name, prefix = "terraform/roots/networking/shared-vpc" }
}
data "terraform_remote_state" "platform" {
  backend = "gcs"
  config  = { bucket = var.state_bucket_name, prefix = "terraform/roots/platform/foundation" }
}

module "environment" {
  source                     = "../../../../modules/environment-foundation"
  environment                = "stage"
  project_id                 = var.project_id
  folder_id                  = data.terraform_remote_state.organization.outputs.folder_ids.stage
  billing_account            = var.billing_account
  shared_vpc_host_project_id = data.terraform_remote_state.network.outputs.host_project_id
  subnet_region              = data.terraform_remote_state.network.outputs.subnets.stage.region
  subnet_name                = data.terraform_remote_state.network.outputs.subnets.stage.name
  network_self_link          = data.terraform_remote_state.network.outputs.network_id
  subnetwork_self_link       = data.terraform_remote_state.network.outputs.subnets.stage.self_link
  platform_project_id        = data.terraform_remote_state.platform.outputs.project_id
  platform_service_accounts = {
    config_connector = data.terraform_remote_state.platform.outputs.controller_service_accounts.config-connector
    external_dns     = data.terraform_remote_state.platform.outputs.controller_service_accounts.external-dns
    bootstrap        = data.terraform_remote_state.platform.outputs.controller_service_accounts.bootstrap-runner
    terraform_plan   = data.terraform_remote_state.platform.outputs.controller_service_accounts.terraform-plan
    ansible          = data.terraform_remote_state.platform.outputs.controller_service_accounts.ansible
  }
}
