output "cluster_interface" {
  value = module.cluster.cluster_interface
}
output "cluster_registration" {
  value = merge(module.cluster.cluster_registration, {
    environment = "prod"
    ring        = "ring-04"
    cell        = "cell-07"
    cluster_id  = "prod-r04-c07-gke-01"
  })
}
output "direct_vpc_egress" { value = data.terraform_remote_state.foundation.outputs.direct_vpc_egress }
output "cloud_run_runtime_service_account_email" { value = data.terraform_remote_state.foundation.outputs.cloud_run_runtime_service_account_email }
output "external_dns_service_account_email" { value = data.terraform_remote_state.foundation.outputs.gitops_identity_interface.external_dns_service_account_email }
output "gitops_identity_interface" { value = data.terraform_remote_state.foundation.outputs.gitops_identity_interface }
output "dns_zones" { value = data.terraform_remote_state.network.outputs.dns_zones }
