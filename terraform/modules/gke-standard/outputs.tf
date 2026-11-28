output "cluster_interface" {
  description = "Non-secret cluster registration and GitOps handoff."
  value = {
    name                                       = module.cluster.name
    project_id                                 = var.project_id
    region                                     = var.region
    workload_identity_pool                     = module.cluster.identity_namespace
    bootstrap_node_pool_name                   = "karpenter-bootstrap"
    karpenter_controller_service_account_email = google_service_account.karpenter_controller.email
    karpenter_node_service_account_email       = var.bootstrap_service_account
    external_dns_service_account_email         = try(var.external_dns_identity.service_account_email, null)
    pod_range_names                            = [var.pods_range_name]
    private_nodes                              = true
    private_control_plane                      = false
    network                                    = var.network
    subnetwork                                 = var.subnetwork
  }
}

output "cluster_registration" {
  description = "Non-secret metadata consumed by the bootstrap registration pipeline."
  value = {
    name       = module.cluster.name
    project_id = var.project_id
    region     = var.region
  }
}

output "service_account" {
  description = "GKE managed bootstrap node service account."
  value       = module.cluster.service_account
}
