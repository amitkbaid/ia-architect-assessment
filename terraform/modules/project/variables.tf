variable "name" { type = string }
variable "project_id" { type = string }
variable "folder_id" { type = string }
variable "billing_account" { type = string }
variable "activate_apis" {
  type    = list(string)
  default = []
}
variable "shared_vpc_host_project_id" {
  type    = string
  default = ""
}
variable "labels" {
  type    = map(string)
  default = {}
}
