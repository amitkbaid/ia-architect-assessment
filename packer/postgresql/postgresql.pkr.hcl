locals {
  image_family    = "platform-postgresql-${var.postgresql_major}"
  image_name      = "${local.image_family}-${var.content_version}"
  image_self_link = "projects/${var.image_project_id}/global/images/${local.image_name}"

  common_labels = {
    component        = "postgresql"
    managed-by       = "packer"
    os-family        = "debian-12"
    postgresql-major = tostring(var.postgresql_major)
    content-version  = var.content_version
    build-id         = var.build_id
    source-commit    = var.source_commit
  }
}

source "googlecompute" "postgresql" {
  project_id       = var.build_project_id
  image_project_id = var.image_project_id

  source_image            = var.source_image
  source_image_project_id = var.source_image_project_ids

  network_project_id = var.network_project_id
  subnetwork         = var.subnetwork
  zone               = var.zone

  service_account_email = var.build_instance_service_account_email
  scopes                = ["https://www.googleapis.com/auth/cloud-platform"]

  machine_type = var.machine_type
  disk_size    = var.disk_size_gb
  disk_type    = "pd-balanced"

  omit_external_ip = true
  use_internal_ip  = true
  use_os_login     = true

  ssh_username                 = "packer"
  ssh_timeout                  = "10m"
  ssh_clear_authorized_keys    = true
  ssh_disable_agent_forwarding = true
  temporary_key_pair_type      = "ed25519"

  enable_secure_boot          = true
  enable_vtpm                 = true
  enable_integrity_monitoring = true

  metadata = {
    block-project-ssh-keys = "true"
    enable-oslogin         = "TRUE"
  }

  labels = merge(local.common_labels, {
    purpose = "image-build"
  })

  image_name              = local.image_name
  image_family            = local.image_family
  image_description       = "Immutable PostgreSQL ${var.postgresql_major} runtime image; content ${var.content_version}; source ${var.source_commit}."
  image_labels            = local.common_labels
  image_storage_locations = [var.image_storage_location]
}

build {
  name    = "postgresql"
  sources = ["source.googlecompute.postgresql"]

  provisioner "ansible" {
    playbook_file = "${path.root}/../../ansible/playbooks/image-build.yml"
    user          = "packer"
    groups        = ["image_build"]
    timeout       = "30m"

    ansible_env_vars = [
      "ANSIBLE_COLLECTIONS_PATH=${path.root}/../../ansible/.collections",
      "ANSIBLE_HOST_KEY_CHECKING=False",
      "ANSIBLE_NOCOLOR=True",
      "ANSIBLE_ROLES_PATH=${path.root}/../../ansible/roles",
    ]

    extra_arguments = [
      "--extra-vars",
      "postgresql_major_version=${var.postgresql_major} content_version=${var.content_version}",
    ]
  }

  post-processor "manifest" {
    output     = "packer-manifest.json"
    strip_path = true

    custom_data = {
      schema_version   = "1"
      image_self_link  = local.image_self_link
      image_name       = local.image_name
      image_project_id = var.image_project_id
      image_family     = local.image_family
      build_id         = var.build_id
      source_commit    = var.source_commit
      postgresql_major = tostring(var.postgresql_major)
      content_version  = var.content_version
    }
  }
}
