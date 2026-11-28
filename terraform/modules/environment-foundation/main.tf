module "project" {
  source                     = "../project"
  name                       = var.environment
  project_id                 = var.project_id
  folder_id                  = var.folder_id
  billing_account            = var.billing_account
  shared_vpc_host_project_id = var.shared_vpc_host_project_id
  activate_apis = [
    "artifactregistry.googleapis.com", "compute.googleapis.com", "container.googleapis.com",
    "iam.googleapis.com", "run.googleapis.com", "serviceusage.googleapis.com"
  ]
  labels = { environment = var.environment, tenancy = "multi-tenant" }
}

resource "google_service_account" "runtime" {
  for_each     = toset(["cloud-run-runtime", "postgresql", "gke-gitops", "gke-bootstrap"])
  project      = module.project.project_id
  account_id   = each.value
  display_name = "${var.environment} ${each.value}"
}

locals {
  platform_identity_roles = {
    "config-connector/run-admin" = {
      identity = "config_connector"
      role     = "roles/run.admin"
    }
    "config-connector/load-balancer-admin" = {
      identity = "config_connector"
      role     = "roles/compute.loadBalancerAdmin"
    }
    "config-connector/service-usage" = {
      identity = "config_connector"
      role     = "roles/serviceusage.serviceUsageConsumer"
    }
    "bootstrap/container-cluster-admin" = {
      identity = "bootstrap"
      role     = "roles/container.clusterAdmin"
    }
    "bootstrap/service-usage" = {
      identity = "bootstrap"
      role     = "roles/serviceusage.serviceUsageConsumer"
    }
    "terraform-plan/compute-viewer" = {
      identity = "terraform_plan"
      role     = "roles/compute.viewer"
    }
    "terraform-plan/container-viewer" = {
      identity = "terraform_plan"
      role     = "roles/container.viewer"
    }
    "terraform-plan/iam-reviewer" = {
      identity = "terraform_plan"
      role     = "roles/iam.securityReviewer"
    }
    "terraform-plan/run-viewer" = {
      identity = "terraform_plan"
      role     = "roles/run.viewer"
    }
    "ansible/compute-viewer" = {
      identity = "ansible"
      role     = "roles/compute.viewer"
    }
    "ansible/os-admin-login" = {
      identity = "ansible"
      role     = "roles/compute.osAdminLogin"
    }
  }
}

resource "google_project_iam_member" "platform_identity" {
  for_each = local.platform_identity_roles

  project = module.project.project_id
  role    = each.value.role
  member  = "serviceAccount:${var.platform_service_accounts[each.value.identity]}"
}

resource "google_service_account_iam_member" "config_connector_workload_identity" {
  service_account_id = "projects/${var.platform_project_id}/serviceAccounts/${var.platform_service_accounts.config_connector}"
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${module.project.project_id}.svc.id.goog[${var.config_connector_ksa_namespace}/${var.config_connector_ksa_name}]"
}

resource "google_service_account_iam_member" "config_connector_cloud_run_act_as" {
  service_account_id = google_service_account.runtime["cloud-run-runtime"].name
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${var.platform_service_accounts.config_connector}"
}

resource "google_compute_subnetwork_iam_member" "cloud_run_network_user" {
  project    = var.shared_vpc_host_project_id
  region     = var.subnet_region
  subnetwork = var.subnet_name
  role       = "roles/compute.networkUser"
  member     = "serviceAccount:service-${module.project.project_number}@serverless-robot-prod.iam.gserviceaccount.com"
}

resource "google_project_iam_member" "gke_host_service_agent" {
  project = var.shared_vpc_host_project_id
  role    = "roles/container.hostServiceAgentUser"
  member  = "serviceAccount:service-${module.project.project_number}@container-engine-robot.iam.gserviceaccount.com"
}

resource "google_compute_subnetwork_iam_member" "gke_bootstrap_network_user" {
  project    = var.shared_vpc_host_project_id
  region     = var.subnet_region
  subnetwork = var.subnet_name
  role       = "roles/compute.networkUser"
  member     = "serviceAccount:${google_service_account.runtime["gke-bootstrap"].email}"
}
