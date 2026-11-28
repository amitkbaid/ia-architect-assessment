locals {
  karpenter_controller_permissions = [
    "compute.disks.create",
    "compute.disks.setLabels",
    "compute.images.get",
    "compute.images.list",
    "compute.instanceGroupManagers.get",
    "compute.instances.create",
    "compute.instances.createTagBinding",
    "compute.instances.delete",
    "compute.instances.get",
    "compute.instances.list",
    "compute.instances.setLabels",
    "compute.instances.setMetadata",
    "compute.instances.setServiceAccount",
    "compute.instances.setTags",
    "compute.instanceTemplates.get",
    "compute.instanceTemplates.list",
    "compute.machineTypes.get",
    "compute.machineTypes.list",
    "compute.networks.get",
    "compute.projects.get",
    "compute.regions.get",
    "compute.subnetworks.get",
    "compute.subnetworks.use",
    "compute.subnetworks.useExternalIp",
    "compute.zones.list",
    "compute.zoneOperations.get",
    "container.clusters.get",
    "container.clusters.list",
    "container.clusters.update",
  ]
}

resource "google_service_account" "karpenter_controller" {
  project      = var.project_id
  account_id   = substr("${var.name}-karpenter", 0, 30)
  display_name = "${var.name} Karpenter controller"
}

resource "google_project_iam_custom_role" "karpenter_controller" {
  project     = var.project_id
  role_id     = substr(replace("${var.name}_karpenter", "-", "_"), 0, 64)
  title       = "${var.name} Karpenter Controller"
  description = "Pinned minimal permissions for the Karpenter GCP controller."
  permissions = local.karpenter_controller_permissions
}

resource "google_project_iam_member" "karpenter_controller" {
  project = var.project_id
  role    = google_project_iam_custom_role.karpenter_controller.name
  member  = "serviceAccount:${google_service_account.karpenter_controller.email}"
}

resource "google_project_iam_member" "karpenter_node" {
  project = var.project_id
  role    = "roles/container.nodeServiceAccount"
  member  = "serviceAccount:${var.bootstrap_service_account}"
}

resource "google_service_account_iam_member" "karpenter_attach_node_identity" {
  service_account_id = "projects/${var.project_id}/serviceAccounts/${var.bootstrap_service_account}"
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${google_service_account.karpenter_controller.email}"
}

resource "google_service_account_iam_member" "karpenter_workload_identity" {
  service_account_id = google_service_account.karpenter_controller.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[karpenter-system/karpenter]"
}

resource "google_service_account_iam_member" "external_dns_workload_identity" {
  count = var.external_dns_identity == null ? 0 : 1

  service_account_id = "projects/${var.external_dns_identity.project_id}/serviceAccounts/${var.external_dns_identity.service_account_email}"
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${module.cluster.identity_namespace}[external-dns/external-dns]"
}

resource "google_compute_subnetwork_iam_member" "karpenter_controller" {
  project    = var.network_project_id
  region     = var.region
  subnetwork = var.subnetwork_name
  role       = "roles/compute.networkUser"
  member     = "serviceAccount:${google_service_account.karpenter_controller.email}"
}

module "cluster" {
  source  = "terraform-google-modules/kubernetes-engine/google//modules/private-cluster"
  version = "46.0.0"

  project_id = var.project_id
  name       = var.name
  region     = var.region

  network           = var.network
  subnetwork        = var.subnetwork
  ip_range_pods     = var.pods_range_name
  ip_range_services = var.services_range_name

  regional                   = true
  create_service_account     = false
  service_account            = var.bootstrap_service_account
  remove_default_node_pool   = true
  enable_private_nodes       = true
  enable_private_endpoint    = false
  master_ipv4_cidr_block     = var.master_ipv4_cidr_block
  master_authorized_networks = var.master_authorized_networks

  enable_shielded_nodes      = true
  network_policy             = false
  horizontal_pod_autoscaling = true
  http_load_balancing        = true
  identity_namespace         = "enabled"
  deletion_protection        = true

  cluster_resource_labels = merge(var.labels, {
    "capacity-owner" = "karpenter"
  })

  node_pools = [{
    name               = "karpenter-bootstrap"
    machine_type       = var.bootstrap_machine_type
    min_count          = var.bootstrap_min_nodes
    max_count          = var.bootstrap_max_nodes
    initial_node_count = var.bootstrap_min_nodes
    auto_repair        = true
    auto_upgrade       = true
    disk_type          = "pd-balanced"
    disk_size_gb       = 100
    image_type         = "COS_CONTAINERD"
    spot               = false
  }]

  node_pools_labels = {
    all = {
      "node-owner" = "gke-managed"
      "workload"   = "karpenter-controller"
    }
  }

  node_pools_taints = {
    all = [{
      key    = "platform.example.com/bootstrap"
      value  = "true"
      effect = "NO_SCHEDULE"
    }]
  }

  node_pools_tags = {
    all = ["gke-bootstrap", "private-node"]
  }
}
