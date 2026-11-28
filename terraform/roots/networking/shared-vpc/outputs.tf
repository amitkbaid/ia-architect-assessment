output "host_project_id" { value = module.project.project_id }
output "network_id" { value = module.shared_vpc.network_id }
output "network_name" { value = module.shared_vpc.network_name }
output "subnets" { value = module.shared_vpc.subnets }
output "router_names" { value = module.shared_vpc.router_names }
output "runner_ssh_source_cidrs" { value = module.shared_vpc.runner_ssh_source_cidrs }
output "database_network_inputs" { value = module.shared_vpc.database_network_inputs }
output "dns_zones" { value = module.shared_vpc.dns_zones }
