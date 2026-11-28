variable "project_id" { type = string }
variable "name" { type = string }
variable "region" { type = string }
variable "network" { type = string }
variable "subnetwork" { type = string }
variable "network_project_id" { type = string }
variable "subnetwork_name" { type = string }
variable "pods_range_name" { type = string }
variable "services_range_name" { type = string }
variable "bootstrap_service_account" { type = string }
variable "external_dns_identity" {
  description = "Optional platform ExternalDNS GSA bound to this cluster's external-dns/external-dns KSA."
  type = object({
    project_id            = string
    service_account_email = string
  })
  default = null
}
variable "master_ipv4_cidr_block" { type = string }
variable "master_authorized_networks" {
  type = list(object({
    cidr_block   = string
    display_name = string
  }))
}
variable "bootstrap_machine_type" {
  type    = string
  default = "e2-standard-4"
}
variable "bootstrap_min_nodes" {
  type    = number
  default = 1
}
variable "bootstrap_max_nodes" {
  type    = number
  default = 3
}
variable "labels" {
  type    = map(string)
  default = {}
}
