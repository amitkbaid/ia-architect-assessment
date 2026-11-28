variable "organization_id" { type = string }
variable "state_bucket_name" { type = string }
variable "folder_names" {
  type = map(string)
  default = {
    networking = "Networking"
    dev        = "Development"
    stage      = "Staging"
    uat        = "UAT"
    prod       = "Production"
  }
}
