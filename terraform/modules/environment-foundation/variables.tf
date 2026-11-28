variable "environment" { type = string }
variable "project_id" { type = string }
variable "folder_id" { type = string }
variable "billing_account" { type = string }
variable "shared_vpc_host_project_id" { type = string }
variable "subnet_region" { type = string }
variable "subnet_name" { type = string }
variable "network_self_link" { type = string }
variable "subnetwork_self_link" { type = string }
variable "platform_project_id" { type = string }
variable "platform_service_accounts" {
  description = "Explicit platform identities that receive bounded roles in this environment project."
  type = object({
    config_connector = string
    external_dns     = string
    bootstrap        = string
    terraform_plan   = string
    ansible          = string
  })
}
variable "config_connector_ksa_namespace" {
  type    = string
  default = "cnrm-system"
}
variable "config_connector_ksa_name" {
  type    = string
  default = "cnrm-controller-manager"
}
