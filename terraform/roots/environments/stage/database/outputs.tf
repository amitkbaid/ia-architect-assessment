output "mig_interface" { value = module.postgresql.mig_interface }
output "image_self_link" { value = module.postgresql.image_self_link }
output "runtime_interface" {
  description = "Non-secret Terraform-to-Ansible runtime and network handoff."
  value       = merge(module.postgresql.mig_interface, data.terraform_remote_state.network.outputs.database_network_inputs.stage)
}
