locals {
  subnet_list = [
    for environment, subnet in var.subnets : {
      subnet_name           = "${var.network_name}-${environment}"
      subnet_ip             = subnet.ip_cidr_range
      subnet_region         = subnet.region
      subnet_private_access = true
      subnet_flow_logs      = true
      description           = subnet.description
    }
  ]

  secondary_ranges = {
    for environment, subnet in var.subnets : "${var.network_name}-${environment}" => [
      {
        range_name    = "${environment}-gke-pods"
        ip_cidr_range = subnet.pods_ip_cidr_range
      },
      {
        range_name    = "${environment}-gke-services"
        ip_cidr_range = subnet.services_ip_cidr_range
      }
    ]
  }

  regions = toset([for subnet in values(var.subnets) : subnet.region])

  database_subnets = {
    for environment, subnet in var.subnets : environment => subnet
    if environment != "platform"
  }
}

module "network" {
  source  = "terraform-google-modules/network/google"
  version = "18.3.1"

  project_id                             = var.project_id
  network_name                           = var.network_name
  routing_mode                           = var.routing_mode
  shared_vpc_host                        = true
  delete_default_internet_gateway_routes = false
  subnets                                = local.subnet_list
  secondary_ranges                       = local.secondary_ranges
}

module "cloud_router" {
  for_each = local.regions

  source  = "terraform-google-modules/cloud-router/google"
  version = "9.0.0"

  project_id = var.project_id
  region     = each.value
  name       = "${var.network_name}-${each.value}-router"
  network    = module.network.network_id
  bgp = {
    asn = var.router_asn
  }
  nats = [{
    name                               = "${var.network_name}-${each.value}-nat"
    nat_ip_allocate_option             = "AUTO_ONLY"
    source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
    log_config = {
      enable = true
      filter = "ERRORS_ONLY"
    }
  }]
}

resource "google_compute_firewall" "postgresql_runner_ssh" {
  for_each = local.database_subnets

  project     = var.project_id
  name        = "${var.network_name}-${each.key}-postgresql-ssh"
  network     = module.network.network_id
  description = "Allow platform runner SSH only to the ${each.key} PostgreSQL MIG."
  direction   = "INGRESS"
  priority    = 1000

  source_ranges = var.runner_ssh_source_cidrs
  target_tags   = ["${each.key}-postgresql"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_firewall" "postgresql_replication" {
  for_each = local.database_subnets

  project     = var.project_id
  name        = "${var.network_name}-${each.key}-postgresql-replication"
  network     = module.network.network_id
  description = "Allow PostgreSQL replication only inside the ${each.key} primary subnet."
  direction   = "INGRESS"
  priority    = 1000

  source_ranges = [each.value.ip_cidr_range]
  target_tags   = ["${each.key}-postgresql"]

  allow {
    protocol = "tcp"
    ports    = ["5432"]
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_firewall" "postgresql_clients" {
  for_each = local.database_subnets

  project     = var.project_id
  name        = "${var.network_name}-${each.key}-postgresql-clients"
  network     = module.network.network_id
  description = "Allow ${each.key} GKE pod clients to reach only the ${each.key} PostgreSQL MIG."
  direction   = "INGRESS"
  priority    = 1000

  source_ranges = [each.value.pods_ip_cidr_range]
  target_tags   = ["${each.key}-postgresql"]

  allow {
    protocol = "tcp"
    ports    = ["5432"]
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_dns_managed_zone" "public_product" {
  project     = var.project_id
  name        = var.public_dns_zone.name
  dns_name    = var.public_dns_zone.dns_name
  description = var.public_dns_zone.description
  visibility  = "public"
  labels      = var.labels
}

resource "google_dns_managed_zone" "private_internal" {
  project     = var.project_id
  name        = var.private_dns_zone.name
  dns_name    = var.private_dns_zone.dns_name
  description = var.private_dns_zone.description
  visibility  = "private"
  labels      = var.labels

  private_visibility_config {
    networks {
      network_url = module.network.network_id
    }
  }
}
