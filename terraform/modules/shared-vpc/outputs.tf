output "network_id" {
  description = "Fully qualified Shared VPC network ID."
  value       = module.network.network_id
}

output "network_name" {
  description = "Shared VPC network name."
  value       = module.network.network_name
}

output "subnets" {
  description = "Stable environment-to-subnet contract for downstream roots."
  value = {
    for environment, subnet in var.subnets : environment => {
      project                = var.project_id
      name                   = "${var.network_name}-${environment}"
      self_link              = module.network.subnets["${subnet.region}/${var.network_name}-${environment}"].self_link
      region                 = subnet.region
      ip_cidr_range          = subnet.ip_cidr_range
      pods_ip_cidr_range     = subnet.pods_ip_cidr_range
      services_ip_cidr_range = subnet.services_ip_cidr_range
      pods_range_name        = "${environment}-gke-pods"
      services_range_name    = "${environment}-gke-services"
    }
  }
}

output "runner_ssh_source_cidrs" {
  description = "Platform runner CIDRs used by the narrowly targeted SSH firewall rules."
  value       = var.runner_ssh_source_cidrs
}

output "database_network_inputs" {
  description = "Per-environment network and DNS handoff for PostgreSQL runtime automation."
  value = {
    for environment, subnet in local.database_subnets : environment => {
      postgresql_replication_cidrs        = [subnet.ip_cidr_range]
      postgresql_client_cidrs             = [subnet.pods_ip_cidr_range]
      postgresql_runner_ssh_cidrs         = var.runner_ssh_source_cidrs
      postgresql_target_tag               = "${environment}-postgresql"
      postgresql_primary_dns_project_id   = var.project_id
      postgresql_primary_dns_managed_zone = google_dns_managed_zone.private_internal.name
      postgresql_primary_dns_name         = "postgresql-primary.${environment}.${google_dns_managed_zone.private_internal.dns_name}"
    }
  }
}

output "dns_zones" {
  description = "Stable managed-zone identifiers for ExternalDNS, bootstrap, and runtime automation."
  value = {
    public = {
      project_id = var.project_id
      name       = google_dns_managed_zone.public_product.name
      dns_name   = google_dns_managed_zone.public_product.dns_name
      visibility = google_dns_managed_zone.public_product.visibility
    }
    private = {
      project_id = var.project_id
      name       = google_dns_managed_zone.private_internal.name
      dns_name   = google_dns_managed_zone.private_internal.dns_name
      visibility = google_dns_managed_zone.private_internal.visibility
      network    = module.network.network_id
    }
  }
}

output "router_names" {
  description = "Cloud Router names by region."
  value       = { for region, router in module.cloud_router : region => router.router.name }
}
