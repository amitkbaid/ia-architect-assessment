variable "project_id" {
  description = "Shared VPC host project ID."
  type        = string
}

variable "network_name" {
  description = "Name of the custom-mode Shared VPC network."
  type        = string
}

variable "routing_mode" {
  description = "VPC dynamic routing mode."
  type        = string
  default     = "GLOBAL"

  validation {
    condition     = contains(["GLOBAL", "REGIONAL"], var.routing_mode)
    error_message = "routing_mode must be GLOBAL or REGIONAL."
  }
}

variable "subnets" {
  description = "Environment subnets and their GKE secondary ranges."
  type = map(object({
    region                 = string
    ip_cidr_range          = string
    pods_ip_cidr_range     = string
    services_ip_cidr_range = string
    description            = optional(string, "")
  }))

  validation {
    condition     = contains(keys(var.subnets), "platform")
    error_message = "subnets must include the platform subnet used by shared runners."
  }
}

variable "runner_ssh_source_cidrs" {
  description = "Narrow platform runner CIDRs permitted to SSH to environment PostgreSQL MIGs."
  type        = list(string)

  validation {
    condition = length(var.runner_ssh_source_cidrs) > 0 && alltrue([
      for cidr in var.runner_ssh_source_cidrs : can(cidrhost(cidr, 0))
    ])
    error_message = "runner_ssh_source_cidrs must contain at least one valid CIDR."
  }
}

variable "public_dns_zone" {
  description = "Authoritative public product DNS zone managed by Terraform."
  type = object({
    name        = string
    dns_name    = string
    description = optional(string, "Public product endpoints")
  })

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,61}[a-z0-9]$", var.public_dns_zone.name)) && endswith(var.public_dns_zone.dns_name, ".")
    error_message = "public_dns_zone requires a valid managed-zone name and an absolute DNS suffix ending in a dot."
  }
}

variable "private_dns_zone" {
  description = "VPC-visible private zone used for internal gateway and database writer names."
  type = object({
    name        = string
    dns_name    = string
    description = optional(string, "Private platform endpoints")
  })

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,61}[a-z0-9]$", var.private_dns_zone.name)) && endswith(var.private_dns_zone.dns_name, ".")
    error_message = "private_dns_zone requires a valid managed-zone name and an absolute DNS suffix ending in a dot."
  }
}

variable "router_asn" {
  description = "Private ASN used by each regional Cloud Router."
  type        = number
  default     = 64514
}

variable "labels" {
  description = "Labels used on supporting resources where supported."
  type        = map(string)
  default     = {}
}
