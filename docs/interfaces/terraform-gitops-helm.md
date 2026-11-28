# Accepted Terraform to GitOps/Helm Contract

Status: v2 repair fields accepted by the coordinator on 2026-11-25 after independent review findings H6/H7/M2.

Consumers: bootstrap pipeline, Argo CD/GitOps, and Helm workstreams.

Each environment cell root publishes:

```hcl
cluster_registration = {
  name        = string
  project_id  = string
  region      = string
  environment = string
  ring        = string
  cell        = string
  cluster_id  = string
}

direct_vpc_egress = {
  network_project_id = string
  network            = string # fully qualified Shared VPC network self-link
  subnetwork         = string # fully qualified regional subnet self-link
  region             = string
}

cloud_run_runtime_service_account_email = string

gitops_identity_interface = {
  cloud_run_runtime_service_account_email = string
  config_connector_service_account_email  = string
  config_connector_ksa_namespace          = string
  config_connector_ksa_name               = string
  external_dns_service_account_email      = string
  external_dns_ksa_namespace              = "external-dns"
  external_dns_ksa_name                   = "external-dns"
  platform_project_id                     = string
}

external_dns_service_account_email = string

dns_zones = {
  public = {
    project_id = string
    name       = string
    dns_name   = string
    visibility = "public"
  }
  private = {
    project_id = string
    name       = string
    dns_name   = string
    visibility = "private"
    network    = string
  }
}
```

The GKE module publishes:

```hcl
cluster_interface = {
  name                     = string
  project_id               = string
  region                   = string
  workload_identity_pool   = string
  bootstrap_node_pool_name = "karpenter-bootstrap"
  karpenter_controller_service_account_email = string
  karpenter_node_service_account_email = string
  pod_range_names          = list(string)
  private_nodes            = true
  private_control_plane    = false
  network                  = string
  subnetwork               = string
}
```

No output contains kubeconfig, tokens, credentials, client certificates, or certificate-authority payloads. The bootstrap pipeline uses registration metadata with short-lived authentication. Argo supplies environment/ring/cell/cluster placement labels to Helm applications.

The authenticated GitOps overlay consumes these exact non-secret output fields;
it must not reconstruct service-account emails, projects, VPC self-links, or
managed-zone names. Checked-in interface values are synthetic fixtures only.
The same overlay may copy the Config Connector KSA/GSA fields into controller
bootstrap configuration, but it may not store a GCP credential.

Config Connector runs once in the central platform GKE cluster. The bootstrap
path creates its namespaced `ConfigConnectorContext` resources there for the
environment/cell identities published by Terraform. Workload clusters do not
install Config Connector; they are registered with Argo CD for GKE workload,
Karpenter, mesh, and ExternalDNS reconciliation.

Every workload cell independently binds the published ExternalDNS GSA to
`serviceAccount:<cluster workload_identity_pool>[external-dns/external-dns]`.
GitOps annotates that exact KSA with the scalar
`external_dns_service_account_email`; a platform-cluster-only Workload
Identity binding is not sufficient.

The platform foundation additionally publishes the exact bootstrap inputs:

```hcl
github_workload_identity_provider = string
github_workload_identity_subjects = map(object({
  identity              = string
  environment           = string
  workflow_ref          = string
  ref                   = "refs/heads/main"
  subject               = string
  principal             = string
}))
controller_service_accounts       = map(string)
controller_workload_identities = map(object({
  identity              = string
  service_account_email = string
  kubernetes_namespace  = string
  kubernetes_name       = string
  workload_identity_member = string
}))
dns_zones = object({ public = object(...), private = object(...) })
packer_network_interface = {
  network_project_id            = string
  subnetwork                    = string
  subnetwork_self_link          = string
  runner_ssh_source_cidrs       = list(string)
  builder_service_account_email = string
}
```

The subject map contains exactly six protected purposes: Terraform PR plan,
Terraform main apply, Packer image build, platform bootstrap, and Ansible
non-production/production.
The provider condition admits only the matching repository, `workflow_ref`,
allowed ref and protected environment tuple. Plan accepts only PR merge refs
with base `main`; mutation workflows accept only the main-branch ref. These are ordinary direct
workflows; `job_workflow_ref` is intentionally not used because that claim is
for reusable-workflow jobs. Each GSA
binds only its exact subject principal; a repository-wide principal set is
forbidden because it would permit cross-purpose impersonation.

The workload-identity map is keyed by binding record, not only by GSA. Its
accepted keys are `config-connector`, `external-dns`,
`terraform-bootstrap-runner`, `packer-runner`, `ansible-nonprod-runner`, and
`ansible-prod-runner`. The last two records intentionally bind distinct KSAs
to the same `ansible` GSA. Runner namespaces/KSAs are respectively
`runner-terraform/terraform-bootstrap-runner`,
`runner-packer/packer-runner`,
`runner-ansible-nonprod/ansible-runner`, and
`runner-ansible-prod/ansible-runner`.

`karpenter_controller_service_account_email` is the GCP identity bound through Workload Identity to the Karpenter controller KSA. `karpenter_node_service_account_email` is the distinct node identity placed in `GCENodeClass.spec.serviceAccount`; GitOps must infer neither identity. `pod_range_names` identifies the Terraform-owned GKE pod secondary range used by Karpenter networking. The initial implementation may use the cluster module's dedicated node service account for both bootstrap and Karpenter-provisioned nodes, but the controller identity remains separate.

GitOps consumes the fully qualified network/subnetwork references for Config Connector Cloud Run Direct VPC egress objects. It must not reconstruct those identifiers from naming conventions.
