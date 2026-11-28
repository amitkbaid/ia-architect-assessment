output "project_id" { value = module.project.project_id }
output "project_number" { value = module.project.project_number }
output "runtime_service_accounts" { value = { for key, sa in google_service_account.runtime : key => sa.email } }
output "cloud_run_runtime_service_account_email" {
  description = "Exact environment Cloud Run runtime identity consumed by GitOps/KCC."
  value       = google_service_account.runtime["cloud-run-runtime"].email
}
output "direct_vpc_egress" {
  description = "GitOps input for cell Cloud Run Direct VPC egress."
  value = {
    network_project_id = var.shared_vpc_host_project_id
    network            = var.network_self_link
    subnetwork         = var.subnetwork_self_link
    region             = var.subnet_region
  }
}
output "gitops_identity_interface" {
  description = "Non-secret identity names consumed by authenticated GitOps overlays."
  value = {
    cloud_run_runtime_service_account_email = google_service_account.runtime["cloud-run-runtime"].email
    config_connector_service_account_email  = var.platform_service_accounts.config_connector
    config_connector_ksa_namespace          = var.config_connector_ksa_namespace
    config_connector_ksa_name               = var.config_connector_ksa_name
    external_dns_service_account_email      = var.platform_service_accounts.external_dns
    external_dns_ksa_namespace              = "external-dns"
    external_dns_ksa_name                   = "external-dns"
    platform_project_id                     = var.platform_project_id
  }
}
