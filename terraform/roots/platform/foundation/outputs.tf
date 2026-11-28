output "project_id" { value = var.platform_project_id }
output "network_id" { value = data.terraform_remote_state.network.outputs.network_id }
output "platform_subnet" { value = data.terraform_remote_state.network.outputs.subnets.platform }
output "controller_service_accounts" { value = { for key, sa in google_service_account.controller : key => sa.email } }
output "github_workload_identity_provider" { value = google_iam_workload_identity_pool_provider.github.name }
output "github_workload_identity_subjects" {
  description = "Exact purpose-scoped GitHub OIDC subjects and claims accepted by each privileged service account."
  value = {
    for purpose, trust in local.github_federated_trust : purpose => {
      identity     = trust.identity
      environment  = trust.environment
      workflow_ref = trust.workflow_ref
      ref          = trust.ref
      subject      = "repo:${var.github_repository}:environment:${trust.environment}"
      principal    = "principal://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/subject/repo:${var.github_repository}:environment:${trust.environment}"
    }
  }
}
output "controller_workload_identities" {
  value = {
    for binding, subject in local.controller_ksa_bindings : binding => {
      identity                 = subject.identity
      service_account_email    = google_service_account.controller[subject.identity].email
      kubernetes_namespace     = subject.namespace
      kubernetes_name          = subject.name
      workload_identity_member = "serviceAccount:${var.platform_project_id}.svc.id.goog[${subject.namespace}/${subject.name}]"
    }
  }
}
output "dns_zones" { value = data.terraform_remote_state.network.outputs.dns_zones }
output "packer_network_interface" {
  value = {
    network_project_id            = data.terraform_remote_state.network.outputs.host_project_id
    subnetwork                    = data.terraform_remote_state.network.outputs.subnets.platform.name
    subnetwork_self_link          = data.terraform_remote_state.network.outputs.subnets.platform.self_link
    runner_ssh_source_cidrs       = data.terraform_remote_state.network.outputs.runner_ssh_source_cidrs
    builder_service_account_email = google_service_account.controller["packer"].email
  }
}
