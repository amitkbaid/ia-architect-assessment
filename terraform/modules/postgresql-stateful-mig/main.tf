locals {
  data_device_name = "postgres-data"
  labels = merge(var.labels, {
    component  = "postgresql"
    db_cluster = var.name
    managed_by = "terraform"
  })
}

resource "google_compute_instance_template" "postgresql" {
  project      = var.project_id
  name_prefix  = "${var.name}-"
  machine_type = var.machine_type
  region       = var.region
  labels       = local.labels
  tags         = ["postgresql", var.name]

  disk {
    source_image = var.image_self_link
    auto_delete  = true
    boot         = true
    disk_type    = "pd-balanced"
    disk_size_gb = 30
    mode         = "READ_WRITE"
  }

  disk {
    auto_delete  = false
    boot         = false
    device_name  = local.data_device_name
    disk_type    = var.data_disk_type
    disk_size_gb = var.data_disk_size_gb
    mode         = "READ_WRITE"
    type         = "PERSISTENT"
  }

  network_interface {
    network    = var.network
    subnetwork = var.subnetwork
  }

  service_account {
    email  = var.service_account_email
    scopes = ["https://www.googleapis.com/auth/cloud-platform"]
  }

  metadata = {
    enable-oslogin          = "TRUE"
    enable-guest-attributes = "TRUE"
    block-project-ssh-keys  = "TRUE"
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_compute_region_instance_group_manager" "postgresql" {
  project                   = var.project_id
  name                      = var.name
  region                    = var.region
  base_instance_name        = var.name
  target_size               = 2
  distribution_policy_zones = var.zones

  version {
    name              = "immutable-image"
    instance_template = google_compute_instance_template.postgresql.id
  }

  stateful_disk {
    device_name = local.data_device_name
    delete_rule = "NEVER"
  }

  update_policy {
    type                           = "OPPORTUNISTIC"
    instance_redistribution_type   = "NONE"
    minimal_action                 = "REPLACE"
    most_disruptive_allowed_action = "REPLACE"
    replacement_method             = "RECREATE"
    max_surge_fixed                = 0
    max_unavailable_fixed          = 1
  }

  lifecycle {
    precondition {
      condition     = length(var.zones) >= 2
      error_message = "The PostgreSQL regional MIG requires at least two zones."
    }
  }
}
