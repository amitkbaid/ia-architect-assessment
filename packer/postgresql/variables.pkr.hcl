variable "build_project_id" {
  type        = string
  description = "Service project in which the temporary image-builder VM runs."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.build_project_id))
    error_message = "The build project ID must be a valid GCP project ID."
  }
}

variable "image_project_id" {
  type        = string
  description = "Project in which the immutable PostgreSQL image is published."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.image_project_id))
    error_message = "The image project ID must be a valid GCP project ID."
  }
}

variable "network_project_id" {
  type        = string
  description = "Shared VPC host project used by the temporary builder VM."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.network_project_id))
    error_message = "The network project ID must be a valid GCP project ID."
  }
}

variable "subnetwork" {
  type        = string
  description = "Name or self-link of the Shared VPC subnet used for the private builder VM."

  validation {
    condition     = length(trimspace(var.subnetwork)) > 0
    error_message = "The subnetwork must not be empty."
  }
}

variable "zone" {
  type        = string
  description = "Zone in which the temporary builder VM runs."
  default     = "asia-south1-a"

  validation {
    condition     = can(regex("^[a-z]+-[a-z]+[0-9]-[a-z]$", var.zone))
    error_message = "The zone must be a valid GCP zone such as asia-south1-a."
  }
}

variable "build_instance_service_account_email" {
  type        = string
  description = "Dedicated service account attached to the temporary builder VM. This is not a credential."

  validation {
    condition     = can(regex("^[a-z0-9-]+@[a-z][a-z0-9-]{4,28}[a-z0-9]\\.iam\\.gserviceaccount\\.com$", var.build_instance_service_account_email))
    error_message = "The build instance service account email must be a valid GCP service account email."
  }
}

variable "source_image" {
  type        = string
  description = "Exact Debian image name used as the build input; moving source families are not accepted."

  validation {
    condition     = can(regex("^[a-z]([-a-z0-9]{0,61}[a-z0-9])?$", var.source_image))
    error_message = "The source image must be an exact GCE image name."
  }
}

variable "source_image_project_ids" {
  type        = list(string)
  description = "Ordered projects searched for the exact source image."
  default     = ["debian-cloud"]

  validation {
    condition     = length(var.source_image_project_ids) > 0 && alltrue([for id in var.source_image_project_ids : can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", id))])
    error_message = "The source image project IDs must contain at least one valid project ID."
  }
}

variable "postgresql_major" {
  type        = number
  description = "PostgreSQL major version installed by the accepted build-time Ansible playbook."
  default     = 16

  validation {
    condition     = contains([15, 16, 17], var.postgresql_major)
    error_message = "The PostgreSQL major version must be one of the explicitly supported versions: 15, 16, or 17."
  }
}

variable "content_version" {
  type        = string
  description = "Immutable, human-readable content version. It becomes part of the image name and must never be reused."

  validation {
    condition     = can(regex("^v[0-9]{8}-[0-9]+-[0-9]+$", var.content_version))
    error_message = "The CI content version must use vYYYYMMDD-RUN-ATTEMPT, for example v20261124-1042-1."
  }
}

variable "build_id" {
  type        = string
  description = "Unique CI build identifier recorded in labels and the Packer manifest."

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,31}$", var.build_id))
    error_message = "The build ID must be 1-32 lowercase letters, digits, or hyphens."
  }
}

variable "source_commit" {
  type        = string
  description = "Lowercase Git commit SHA for the exact image-definition revision."

  validation {
    condition     = can(regex("^[0-9a-f]{40}$", var.source_commit))
    error_message = "The source commit must be a full 40-character lowercase Git commit SHA."
  }
}

variable "machine_type" {
  type        = string
  description = "Machine type of the temporary builder VM."
  default     = "e2-standard-2"
}

variable "disk_size_gb" {
  type        = number
  description = "Boot disk size of the temporary builder VM and resulting image. PostgreSQL data is never baked here."
  default     = 20

  validation {
    condition     = var.disk_size_gb >= 20 && var.disk_size_gb <= 100
    error_message = "The disk size must be between 20 and 100 GiB."
  }
}

variable "image_storage_location" {
  type        = string
  description = "Single GCP region or multi-region in which image data is stored."
  default     = "asia"

  validation {
    condition     = length(trimspace(var.image_storage_location)) > 0
    error_message = "The image storage location must not be empty."
  }
}
