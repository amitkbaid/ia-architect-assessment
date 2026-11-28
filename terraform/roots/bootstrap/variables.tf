variable "organization_id" { type = string }
variable "billing_account" { type = string }
variable "platform_project_id" { type = string }
variable "platform_project_name" {
  type    = string
  default = "platform"
}
variable "state_bucket_name" { type = string }
variable "state_bucket_location" {
  type    = string
  default = "ASIA"
}
variable "terraform_principal" {
  description = "Exact service-account member or purpose-scoped federated subject with object access to Terraform state; repository principal sets are rejected."
  type        = string

  validation {
    condition = (
      startswith(var.terraform_principal, "serviceAccount:") ||
      can(regex("^principal://iam\\.googleapis\\.com/projects/[0-9]+/locations/global/workloadIdentityPools/[A-Za-z0-9_-]+/subject/repo:[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+:environment:[A-Za-z0-9_.-]+$", var.terraform_principal))
    )
    error_message = "terraform_principal must be an exact serviceAccount member or an exact principal subject ending in repo:<owner>/<repository>:environment:<environment>; principalSet members are not allowed."
  }
}
