output "mig_interface" {
  description = "Stable discovery data for runtime Ansible."
  value = {
    project_id                  = var.project_id
    region                      = var.region
    name                        = google_compute_region_instance_group_manager.postgresql.name
    instance_labels             = local.labels
    data_device_name            = local.data_device_name
    data_device_path            = "/dev/disk/by-id/google-${local.data_device_name}"
    network_target_tag          = var.name
    node_id_source              = "gce-instance-name"
    target_size                 = 2
    update_policy_type          = "OPPORTUNISTIC"
    replacement_method          = "RECREATE"
    instance_template_self_link = google_compute_instance_template.postgresql.self_link
  }
}

output "instance_template_self_link" {
  value = google_compute_instance_template.postgresql.self_link
}

output "image_self_link" {
  value = var.image_self_link
}
