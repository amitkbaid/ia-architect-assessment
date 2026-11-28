output "project_id" { value = module.environment.project_id }
output "project_number" { value = module.environment.project_number }
output "runtime_service_accounts" { value = module.environment.runtime_service_accounts }
output "cloud_run_runtime_service_account_email" { value = module.environment.cloud_run_runtime_service_account_email }
output "gitops_identity_interface" { value = module.environment.gitops_identity_interface }
output "direct_vpc_egress" { value = module.environment.direct_vpc_egress }
output "environment" { value = "stage" }
