variable "state_bucket_name" { type = string }
variable "project_id" { type = string }
variable "project_name" {
  type    = string
  default = "networking"
}
variable "billing_account" { type = string }
variable "network_name" {
  type    = string
  default = "platform-shared"
}
variable "subnets" {
  type = map(object({
    region                 = string
    ip_cidr_range          = string
    pods_ip_cidr_range     = string
    services_ip_cidr_range = string
  }))
}

variable "runner_ssh_source_cidrs" {
  description = "Platform runner pod or node CIDRs allowed to SSH to private PostgreSQL instances."
  type        = list(string)
}

variable "public_dns_zone" {
  type = object({
    name        = string
    dns_name    = string
    description = optional(string, "Public product endpoints")
  })
}

variable "private_dns_zone" {
  type = object({
    name        = string
    dns_name    = string
    description = optional(string, "Private platform endpoints")
  })
}
