provider "google" { project = var.platform_project_id }

data "terraform_remote_state" "network" {
  backend = "gcs"
  config  = { bucket = var.state_bucket_name, prefix = "terraform/roots/networking/shared-vpc" }
}

data "terraform_remote_state" "bootstrap" {
  backend = "gcs"
  config = {
    bucket = var.state_bucket_name
    prefix = "terraform/roots/bootstrap"
  }
}

locals {
  services = toset([
    "artifactregistry.googleapis.com", "compute.googleapis.com", "container.googleapis.com",
    "dns.googleapis.com", "iam.googleapis.com", "iamcredentials.googleapis.com", "logging.googleapis.com",
    "monitoring.googleapis.com", "serviceusage.googleapis.com", "sts.googleapis.com"
  ])

  # GitHub's OIDC subject carries the protected environment name. The provider
  # and each service-account binding both fail closed on that exact subject;
  # workflow_ref and ref prevent another workflow or branch from borrowing
  # the same environment approval.
  github_federated_trust = {
    "terraform-plan" = {
      identity     = "terraform-plan"
      environment  = "terraform-plan"
      workflow_ref = "${var.github_repository}/.github/workflows/authenticated-plan.yml@refs/pull/*/merge"
      ref          = "refs/pull/*/merge"
      claim_condition = join(" && ", [
        "assertion.ref.startsWith('refs/pull/')",
        "assertion.ref.endsWith('/merge')",
        "assertion.base_ref == 'main'",
        "assertion.workflow_ref.startsWith('${var.github_repository}/.github/workflows/authenticated-plan.yml@refs/pull/')",
        "assertion.workflow_ref.endsWith('/merge')",
      ])
    }
    "terraform-apply" = {
      identity        = "terraform-apply"
      environment     = "terraform-apply"
      workflow_ref    = "${var.github_repository}/.github/workflows/platform-rollout.yml@refs/heads/main"
      ref             = "refs/heads/main"
      claim_condition = "assertion.ref == 'refs/heads/main' && assertion.workflow_ref == '${var.github_repository}/.github/workflows/platform-rollout.yml@refs/heads/main'"
    }
    "packer-image-build" = {
      identity        = "packer"
      environment     = "packer-image-build"
      workflow_ref    = "${var.github_repository}/.github/workflows/platform-rollout.yml@refs/heads/main"
      ref             = "refs/heads/main"
      claim_condition = "assertion.ref == 'refs/heads/main' && assertion.workflow_ref == '${var.github_repository}/.github/workflows/platform-rollout.yml@refs/heads/main'"
    }
    "platform-bootstrap" = {
      identity        = "bootstrap-runner"
      environment     = "platform-bootstrap"
      workflow_ref    = "${var.github_repository}/.github/workflows/platform-rollout.yml@refs/heads/main"
      ref             = "refs/heads/main"
      claim_condition = "assertion.ref == 'refs/heads/main' && assertion.workflow_ref == '${var.github_repository}/.github/workflows/platform-rollout.yml@refs/heads/main'"
    }
    "ansible-nonproduction" = {
      identity        = "ansible"
      environment     = "ansible-nonproduction"
      workflow_ref    = "${var.github_repository}/.github/workflows/platform-rollout.yml@refs/heads/main"
      ref             = "refs/heads/main"
      claim_condition = "assertion.ref == 'refs/heads/main' && assertion.workflow_ref == '${var.github_repository}/.github/workflows/platform-rollout.yml@refs/heads/main'"
    }
    "ansible-production" = {
      identity        = "ansible"
      environment     = "ansible-production"
      workflow_ref    = "${var.github_repository}/.github/workflows/platform-rollout.yml@refs/heads/main"
      ref             = "refs/heads/main"
      claim_condition = "assertion.ref == 'refs/heads/main' && assertion.workflow_ref == '${var.github_repository}/.github/workflows/platform-rollout.yml@refs/heads/main'"
    }
  }

  github_federated_trust_conditions = [
    for trust in values(local.github_federated_trust) : join(" && ", [
      "assertion.repository == '${var.github_repository}'",
      trust.claim_condition,
      "assertion.sub == 'repo:${var.github_repository}:environment:${trust.environment}'"
    ])
  ]

  platform_identity_project_roles = {
    "bootstrap-runner/container-cluster-admin" = {
      identity = "bootstrap-runner"
      role     = "roles/container.clusterAdmin"
    }
    "bootstrap-runner/service-usage" = {
      identity = "bootstrap-runner"
      role     = "roles/serviceusage.serviceUsageConsumer"
    }
    "terraform-plan/compute-viewer" = {
      identity = "terraform-plan"
      role     = "roles/compute.viewer"
    }
    "terraform-plan/container-viewer" = {
      identity = "terraform-plan"
      role     = "roles/container.viewer"
    }
    "terraform-plan/iam-reviewer" = {
      identity = "terraform-plan"
      role     = "roles/iam.securityReviewer"
    }
    "terraform-plan/service-usage" = {
      identity = "terraform-plan"
      role     = "roles/serviceusage.serviceUsageConsumer"
    }
    "packer/compute-instance-admin" = {
      identity = "packer"
      role     = "roles/compute.instanceAdmin.v1"
    }
    "packer/service-usage" = {
      identity = "packer"
      role     = "roles/serviceusage.serviceUsageConsumer"
    }
    "ansible/compute-viewer" = {
      identity = "ansible"
      role     = "roles/compute.viewer"
    }
    "ansible/os-admin-login" = {
      identity = "ansible"
      role     = "roles/compute.osAdminLogin"
    }
    "ansible/service-usage" = {
      identity = "ansible"
      role     = "roles/serviceusage.serviceUsageConsumer"
    }
  }

  controller_ksa_bindings = {
    config-connector = {
      identity  = "config-connector"
      namespace = "cnrm-system"
      name      = "cnrm-controller-manager"
    }
    external-dns = {
      identity  = "external-dns"
      namespace = "external-dns"
      name      = "external-dns"
    }
    terraform-bootstrap-runner = {
      identity  = "bootstrap-runner"
      namespace = "runner-terraform"
      name      = "terraform-bootstrap-runner"
    }
    packer-runner = {
      identity  = "packer"
      namespace = "runner-packer"
      name      = "packer-runner"
    }
    ansible-nonprod-runner = {
      identity  = "ansible"
      namespace = "runner-ansible-nonprod"
      name      = "ansible-runner"
    }
    ansible-prod-runner = {
      identity  = "ansible"
      namespace = "runner-ansible-prod"
      name      = "ansible-runner"
    }
  }
}

resource "google_project_service" "platform" {
  for_each           = local.services
  project            = var.platform_project_id
  service            = each.value
  disable_on_destroy = false
}

resource "google_compute_shared_vpc_service_project" "platform" {
  host_project    = data.terraform_remote_state.network.outputs.host_project_id
  service_project = var.platform_project_id

  depends_on = [google_project_service.platform]
}

resource "google_project_iam_member" "gke_host_service_agent" {
  project = data.terraform_remote_state.network.outputs.host_project_id
  role    = "roles/container.hostServiceAgentUser"
  member  = "serviceAccount:service-${data.terraform_remote_state.bootstrap.outputs.platform_project_number}@container-engine-robot.iam.gserviceaccount.com"
}

resource "google_service_account" "controller" {
  for_each     = toset(["config-connector", "external-dns", "bootstrap-runner", "terraform-plan", "terraform-apply", "packer", "ansible", "gke-bootstrap"])
  project      = var.platform_project_id
  account_id   = each.value
  display_name = "Platform ${each.value} identity"
}

resource "google_iam_workload_identity_pool" "github" {
  project                   = var.platform_project_id
  workload_identity_pool_id = var.github_workload_identity_pool_id
  display_name              = "GitHub Actions"
  description               = "Purpose-scoped federation for protected platform workflows."
  disabled                  = false
}

resource "google_iam_workload_identity_pool_provider" "github" {
  project                            = var.platform_project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = var.github_workload_identity_provider_id
  display_name                       = "GitHub protected workflows"
  description                        = "Accepts only exact main-branch workflow and protected-environment tuples."

  attribute_mapping = {
    "google.subject"         = "assertion.sub"
    "attribute.repository"   = "assertion.repository"
    "attribute.ref"          = "assertion.ref"
    "attribute.base_ref"     = "assertion.base_ref"
    "attribute.workflow_ref" = "assertion.workflow_ref"
  }
  attribute_condition = join(" || ", [for condition in local.github_federated_trust_conditions : "(${condition})"])

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

resource "google_service_account_iam_member" "github_workload_identity" {
  for_each = local.github_federated_trust

  service_account_id = google_service_account.controller[each.value.identity].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principal://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/subject/repo:${var.github_repository}:environment:${each.value.environment}"
}

check "github_federated_trust_is_purpose_scoped" {
  assert {
    condition = (
      length(local.github_federated_trust) == 6 &&
      length(distinct([for trust in values(local.github_federated_trust) : "${trust.workflow_ref}|${trust.environment}"])) == 6 &&
      setequals(toset([for trust in values(local.github_federated_trust) : trust.identity]), toset(["bootstrap-runner", "terraform-plan", "terraform-apply", "packer", "ansible"]))
    )
    error_message = "GitHub federation must retain the five approved purpose-specific workflow/environment tuples on refs/heads/main."
  }
}

resource "google_service_account_iam_member" "controller_workload_identity" {
  for_each = local.controller_ksa_bindings

  service_account_id = google_service_account.controller[each.value.identity].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.platform_project_id}.svc.id.goog[${each.value.namespace}/${each.value.name}]"
}

resource "google_project_iam_member" "platform_identity" {
  for_each = local.platform_identity_project_roles

  project = var.platform_project_id
  role    = each.value.role
  member  = "serviceAccount:${google_service_account.controller[each.value.identity].email}"
}

resource "google_storage_bucket_iam_member" "terraform_plan_state" {
  bucket = data.terraform_remote_state.bootstrap.outputs.state_bucket_name
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.controller["terraform-plan"].email}"
}

resource "google_storage_bucket_iam_member" "terraform_apply_state" {
  bucket = data.terraform_remote_state.bootstrap.outputs.state_bucket_name
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.controller["terraform-apply"].email}"
}

resource "google_organization_iam_member" "terraform_apply" {
  for_each = toset([
    "roles/compute.admin",
    "roles/container.admin",
    "roles/dns.admin",
    "roles/iam.securityAdmin",
    "roles/iam.serviceAccountAdmin",
    "roles/iam.serviceAccountUser",
    "roles/iam.workloadIdentityPoolAdmin",
    "roles/resourcemanager.folderAdmin",
    "roles/resourcemanager.projectCreator",
    "roles/resourcemanager.projectIamAdmin",
    "roles/serviceusage.serviceUsageAdmin",
    "roles/storage.admin",
  ])

  org_id = var.organization_id
  role   = each.value
  member = "serviceAccount:${google_service_account.controller["terraform-apply"].email}"
}

resource "google_billing_account_iam_member" "terraform_apply" {
  billing_account_id = var.billing_account
  role               = "roles/billing.user"
  member             = "serviceAccount:${google_service_account.controller["terraform-apply"].email}"
}

resource "google_service_account_iam_member" "packer_act_as_self" {
  service_account_id = google_service_account.controller["packer"].name
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${google_service_account.controller["packer"].email}"
}

resource "google_compute_subnetwork_iam_member" "gke_bootstrap_network_user" {
  project    = data.terraform_remote_state.network.outputs.host_project_id
  region     = data.terraform_remote_state.network.outputs.subnets.platform.region
  subnetwork = data.terraform_remote_state.network.outputs.subnets.platform.name
  role       = "roles/compute.networkUser"
  member     = "serviceAccount:${google_service_account.controller["gke-bootstrap"].email}"
}

resource "google_compute_subnetwork_iam_member" "packer_network_user" {
  project    = data.terraform_remote_state.network.outputs.host_project_id
  region     = data.terraform_remote_state.network.outputs.subnets.platform.region
  subnetwork = data.terraform_remote_state.network.outputs.subnets.platform.name
  role       = "roles/compute.networkUser"
  member     = "serviceAccount:${google_service_account.controller["packer"].email}"
}

resource "google_compute_firewall" "packer_builder_ssh" {
  project     = data.terraform_remote_state.network.outputs.host_project_id
  name        = "platform-packer-builder-ssh"
  network     = data.terraform_remote_state.network.outputs.network_id
  description = "Allow only VPC-connected platform runners to SSH to private Packer builders."
  direction   = "INGRESS"
  priority    = 1000

  source_ranges           = data.terraform_remote_state.network.outputs.runner_ssh_source_cidrs
  target_service_accounts = [google_service_account.controller["packer"].email]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  log_config {
    metadata = "INCLUDE_ALL_METADATA"
  }
}

resource "google_project_iam_custom_role" "dns_record_manager" {
  project     = data.terraform_remote_state.network.outputs.host_project_id
  role_id     = "platformDnsRecordManager"
  title       = "Platform DNS record manager"
  description = "Create and reconcile records in Terraform-owned managed zones without managing zones."
  permissions = [
    "dns.changes.create",
    "dns.changes.get",
    "dns.changes.list",
    "dns.managedZones.get",
    "dns.managedZones.list",
    "dns.projects.get",
    "dns.resourceRecordSets.create",
    "dns.resourceRecordSets.delete",
    "dns.resourceRecordSets.list",
    "dns.resourceRecordSets.update",
  ]
}

resource "google_project_iam_member" "dns_record_manager" {
  for_each = toset(["external-dns", "ansible"])

  project = data.terraform_remote_state.network.outputs.host_project_id
  role    = google_project_iam_custom_role.dns_record_manager.name
  member  = "serviceAccount:${google_service_account.controller[each.value].email}"
}

resource "google_project_iam_member" "terraform_plan_network" {
  for_each = toset([
    "roles/compute.viewer",
    "roles/dns.reader",
    "roles/iam.securityReviewer",
  ])

  project = data.terraform_remote_state.network.outputs.host_project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.controller["terraform-plan"].email}"
}
