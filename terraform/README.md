# Terraform implementation

This tree owns GCP organization, project, Shared VPC, GKE, and PostgreSQL managed-instance-group foundations. Cloud Run services, load-balancer routing, Karpenter objects, and workload configuration are intentionally GitOps-owned.

## Root order and state

Apply roots only through the authenticated pipeline and in this dependency order:

1. `roots/bootstrap` (initially local state)
2. `roots/organization`
3. `roots/networking/shared-vpc`
4. `roots/platform/foundation`, then `roots/platform/gke`
5. `roots/environments/<environment>/foundation`
6. environment `database` and `cells/<cell>` roots

Every non-bootstrap backend prefix is identical to its directory path. Supply the bucket during initialization rather than copying it into configuration:

```shell
terraform -chdir=terraform/roots/networking/shared-vpc init \
  -backend-config="bucket=acme-platform-tfstate-example"
```

The bootstrap root starts with local state. After its first authorized apply, rename `backend.gcs.tf.example` to `backend.tf` and use `terraform init -migrate-state -backend-config="bucket=..."`. Never commit local state.

Roots read the small set of required upstream outputs through `terraform_remote_state`. Reusable modules receive explicit values and contain no remote-state data sources. Example tfvars under `examples/terraform` contain only human choices; project IDs, CIDRs, regions, and machine types are documentation-safe placeholders.

## Initial cell capacity

- Dev: `cell-01`
- Stage: `cell-01`
- UAT: `cell-01` and `cell-02`
- Production: `cell-01` through `cell-08`, assigned two cells per ring

Each cell is an independent root and GCS state prefix. Control-plane CIDRs are root inputs; the examples use non-overlapping `/28` ranges.

## Packer image input

The authenticated image pipeline extracts only `custom_data.image_self_link` from the accepted Packer manifest and supplies it as:

```hcl
postgres_image_self_link = "projects/acme-platform-example/global/images/platform-postgresql-16-v20261124-01"
```

The database root passes that value to module input `image_self_link`. Its validation accepts a relative or full Compute API image self-link and rejects image-family references.

The platform `packer` service account has `compute.networkUser` only on the
existing platform subnet used by the private builder. A Shared VPC firewall
rule permits TCP/22 to builder VMs only when they use that service account and
the source is one of the configured platform runner CIDRs.

## PostgreSQL runtime handoff

The attached stateful disk device is `postgres-data`. The module derives and
publishes its Linux path as `/dev/disk/by-id/google-postgres-data`; consumers
must not independently rename it. The regional MIG uses an `OPPORTUNISTIC`
update policy with `RECREATE`, so Terraform does not proactively replace either
database member. The protected post-merge workflow discovers the current role,
replaces the replica first, runs runtime Ansible, promotes it, then replaces
and reseeds the former primary.

Each environment database root publishes `runtime_interface`. It combines the
MIG discovery fields with distinct `postgresql_replication_cidrs`,
`postgresql_client_cidrs`, `postgresql_runner_ssh_cidrs`, the exact firewall
target tag, and the private writer DNS name/zone. The Shared VPC has separate
per-environment ingress rules for runner SSH, same-environment replication,
and GKE pod clients on TCP/5432; no database rule has a cross-environment
source range. Terraform creates no writer A record. Runtime Ansible updates
that record during initial configuration or the pipeline's controlled failover.

## GKE handoff

Each cell exports non-secret `cluster_registration`, `cluster_interface`, and `direct_vpc_egress` objects. The explicit Karpenter node identity initially reuses the fixed bootstrap-pool node service account. A separate controller GSA has the provider's pinned custom permission set, Workload Identity binding to `karpenter-system/karpenter`, permission to attach only the explicit node GSA, and network-user access scoped to the cell subnet. The bootstrap pipeline registers clusters with short-lived credentials; no kubeconfig, token, or CA payload enters Terraform outputs.

Cells also export the exact environment Cloud Run runtime service-account
email, the Config Connector KSA/GSA binding, and the Terraform-owned DNS zone
identifiers. GitOps consumes these outputs and the exact Direct VPC network and
subnetwork self-links; it must not reconstruct project, identity, network, or
zone names from conventions.

GKE is Standard with private nodes, a public authorized control-plane endpoint, and one tainted managed `karpenter-bootstrap` pool. Terraform does not create application pools; GitOps installs the community Karpenter GCP provider, and deployed services use Karpenter-managed nodes.

## Federated identities and DNS

The platform foundation creates a GitHub OIDC Workload Identity pool/provider
restricted to five exact `owner/repository`, `refs/heads/main`,
`workflow_ref`, and protected-environment subject tuples. The bootstrap,
plan, Packer, and Ansible service accounts accept only their purpose-specific
`principal://.../subject/...` members; the Ansible identity has separate exact
production and non-production subjects. A repository-wide principal set is
never granted and no key files are created. The protected GitHub environments
and main branch must require reviewer/branch controls in repository settings;
those external settings are prerequisites rather than Terraform resources in
this example. Controller and isolated runner Kubernetes service accounts use
explicit Workload Identity bindings; the shared Ansible GSA accepts both the
non-production and production runner KSA subjects without merging their
namespaces or runner pools. Project roles are predefined,
purpose-specific roles, and DNS record writers use a custom role that cannot
create or delete managed zones.

The networking root owns one authoritative public product zone and one private
zone visible only to the Shared VPC. It exports their project, managed-zone
name, suffix, visibility, and private network. ExternalDNS and runtime Ansible
may reconcile records through the bounded record-manager role. Terraform does
not create customer, cohort, application, gateway, or database-writer records.

## Plan-to-OPA resource mapping

OPA policies should key on `resource_changes[*].type` and `change.after`; community-module internal addresses are not stable APIs. Direct resources have these stable addresses:

- `module.postgresql.google_compute_instance_template.postgresql`
- `module.postgresql.google_compute_region_instance_group_manager.postgresql`
- `module.environment.google_service_account.runtime[...]`
- `module.environment.google_compute_subnetwork_iam_member.cloud_run_network_user`
- `module.environment.google_compute_subnetwork_iam_member.gke_bootstrap_network_user`
- `module.cluster.google_service_account.karpenter_controller`
- `module.cluster.google_project_iam_custom_role.karpenter_controller`
- `module.cluster.google_project_iam_member.karpenter_controller`
- `module.cluster.google_project_iam_member.karpenter_node`
- `module.cluster.google_service_account_iam_member.karpenter_attach_node_identity`
- `module.cluster.google_service_account_iam_member.karpenter_workload_identity`
- `module.cluster.google_compute_subnetwork_iam_member.karpenter_controller`
- `google_storage_bucket.terraform_state`
- `google_storage_bucket_iam_member.terraform_state`
- `google_folder.platform[...]`
- `google_project_service.platform[...]`
- `google_service_account.controller[...]`

The supported community-module boundaries are `module.shared_vpc.module.network`, `module.shared_vpc.module.cloud_router[...]`, `module.cluster.module.cluster`, and the nested `module.project` boundaries. Policies use an address only to identify the PostgreSQL MIG/template or the fixed `karpenter-bootstrap` node pool.

## Local checks

Formatting needs no credentials:

```shell
terraform fmt -check -recursive terraform examples/terraform
```

Schema validation needs downloaded providers/modules but no GCP identity. Initialize with the live backend disabled, then validate:

```shell
terraform -chdir=terraform/roots/environments/dev/cells/cell-01 init -backend=false
terraform -chdir=terraform/roots/environments/dev/cells/cell-01 validate
```

An authoritative plan needs controlled access to the GCS state and read access to GCP. The gated path is `validate -> plan -out -> show -json -> OPA -> approval -> apply the same plan`; apply is disabled in this repository.
