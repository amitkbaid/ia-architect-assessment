variable "state_bucket_name" { type = string }
variable "platform_project_id" { type = string }
variable "organization_id" {
  description = "Organization that receives the steady-state Terraform apply identity's infrastructure-management roles."
  type        = string
}
variable "billing_account" {
  description = "Billing account on which the steady-state Terraform apply identity may attach projects."
  type        = string
}

variable "github_repository" {
  description = "Exact GitHub owner/repository containing the approved main-branch protected workflows."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "github_repository must use owner/repository form."
  }
}

variable "github_workload_identity_pool_id" {
  type    = string
  default = "github-platform"
}

variable "github_workload_identity_provider_id" {
  type    = string
  default = "github-repository"
}
