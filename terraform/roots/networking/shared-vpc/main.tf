data "terraform_remote_state" "organization" {
  backend = "gcs"
  config = {
    bucket = var.state_bucket_name
    prefix = "terraform/roots/organization"
  }
}

module "project" {
  source          = "../../../modules/project"
  name            = var.project_name
  project_id      = var.project_id
  folder_id       = data.terraform_remote_state.organization.outputs.folder_ids.networking
  billing_account = var.billing_account
  activate_apis   = ["compute.googleapis.com", "dns.googleapis.com", "iam.googleapis.com", "serviceusage.googleapis.com"]
  labels          = { purpose = "shared-network" }
}

module "shared_vpc" {
  source                  = "../../../modules/shared-vpc"
  project_id              = module.project.project_id
  network_name            = var.network_name
  subnets                 = var.subnets
  runner_ssh_source_cidrs = var.runner_ssh_source_cidrs
  public_dns_zone         = var.public_dns_zone
  private_dns_zone        = var.private_dns_zone
  labels                  = { managed_by = "terraform", purpose = "platform-dns" }
}
