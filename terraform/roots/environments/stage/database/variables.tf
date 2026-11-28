variable "state_bucket_name" { type = string }
variable "region" { type = string }
variable "zones" { type = list(string) }
variable "machine_type" { type = string }
variable "postgres_image_self_link" {
  description = "Packer manifest custom_data.image_self_link."
  type        = string
}
