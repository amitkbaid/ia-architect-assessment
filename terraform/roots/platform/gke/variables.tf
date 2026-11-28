variable "state_bucket_name" { type = string }
variable "region" { type = string }
variable "master_ipv4_cidr_block" { type = string }
variable "master_authorized_networks" {
  type = list(object({ cidr_block = string, display_name = string }))
}
