variable "project_id" { type = string }
variable "name" { type = string }
variable "region" { type = string }
variable "zones" {
  type = list(string)
  validation {
    condition     = length(var.zones) >= 2
    error_message = "At least two zones are required for the two-instance regional MIG."
  }
}
variable "network" { type = string }
variable "subnetwork" { type = string }
variable "machine_type" { type = string }
variable "image_self_link" {
  description = "Exact immutable Packer-built GCE image self-link; image families are not accepted."
  type        = string
  validation {
    condition = can(regex(
      "^(https://www\\.googleapis\\.com/compute/v1/)?projects/[a-z][a-z0-9-]{4,28}[a-z0-9]/global/images/[a-z]([-a-z0-9]*[a-z0-9])?$",
      var.image_self_link
    ))
    error_message = "image_self_link must identify one immutable image as projects/<project>/global/images/<name> (or its canonical compute API URL), never a family."
  }
}
variable "service_account_email" { type = string }
variable "data_disk_size_gb" {
  type    = number
  default = 100
}
variable "data_disk_type" {
  type    = string
  default = "pd-balanced"
}
variable "labels" {
  type    = map(string)
  default = {}
}
