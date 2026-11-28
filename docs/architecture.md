# Architecture

## Requirement coverage

The assignment asks for four environment types, 15-20 products, 200+ customers, GKE/Cloud Run/instance-group runtimes, multiple products per customer, independent product versions and customization, same-customer data sharing, shared Git/Ansible runners, Terraform, Helm, three diagrams, documentation, and a prompt log.

This implementation maps those requirements as follows:

| Requirement | Architecture and implementation |
|---|---|
| Dev, stage, UAT, prod | Separate environment service projects and subnets. The cell model exists in every environment; lower-environment customer placements are created on demand rather than pre-provisioned for every production customer. |
| 200+ customers | Production begins with eight cells at roughly 25 customers per cell and can add cells or clusters. |
| 15-20 products | The product catalog and thin Helm chart pattern are repeatable per product; a customer namespace can contain multiple independently versioned product releases. |
| GKE | Namespaced product backends deployed through Argo CD and Helm to Karpenter-managed capacity. |
| Cloud Run | One service per environment/cell/product, with tagged immutable revision cohorts and customer host routing through serverless NEGs. |
| Instance Groups | One two-member PostgreSQL regional stateful MIG per environment using an immutable Packer image and runtime Ansible. |
| Version divergence | Customer-product Helm values pin image digests; Cloud Run hostnames map to a tagged revision cohort. |
| Customer customization | Values layer from product -> environment -> ring -> cell -> customer-product. Only approved, non-privileged fields are customer-overridable. |
| Same-customer data sharing | Only production-to-UAT dump, mask, GCS transfer, and restore is approved. Dev and stage use synthetic or independent data. |
| Shared infrastructure | The platform GKE cluster hosts Argo CD, controllers, observability/artifact services, and isolated ephemeral runner pools. |

## Organization, project, and network boundaries

The initial organization model deliberately avoids a project per customer:

```text
organization
├── Platform folder
│   └── platform service project
├── Networking folder
│   └── Shared VPC host project
├── Development folder -> dev service project
├── Staging folder -> stage service project
├── UAT folder -> uat service project
└── Production folder -> prod service project
```

The platform project contains the Terraform state bucket, platform GKE cluster,
controller/runner identities, and shared platform services. The networking
project owns one custom-mode Shared VPC, a subnet and GKE secondary ranges for
each environment plus platform, Cloud Router/NAT, least-privilege PostgreSQL
and Packer-builder firewall rules, an authoritative public product zone, and a
Shared-VPC-visible private internal zone. Environment projects attach as
Shared VPC service projects and contain their Cloud Run, GKE, and PostgreSQL
resources. The database is in the same environment project; its separate
Terraform root is a state/lifecycle boundary, not a project boundary.

CIDRs, regions, organization/billing IDs, project IDs, machine types, and domains are parameters. Checked-in examples are documentation-safe and non-authoritative.

## Cells, rings, and environments

The placement hierarchy is:

```text
root -> environment -> ring -> cell -> cluster -> customer -> product
```

Initial capacity is one dev cell, one stage cell, two UAT cells, and eight production cells. Dev and stage can grow to two cells; UAT can grow to four. Production cells are paired into four ordered rings:

| Ring | Cells and exact initial cluster IDs | Initial intent |
|---|---|---|
| `ring-01` | `cell-01` / `prod-r01-c01-gke-01`; `cell-02` / `prod-r01-c02-gke-01` | First production promotion cohort |
| `ring-02` | `cell-03` / `prod-r02-c03-gke-01`; `cell-04` / `prod-r02-c04-gke-01` | Second cohort |
| `ring-03` | `cell-05` / `prod-r03-c05-gke-01`; `cell-06` / `prod-r03-c06-gke-01` | Third cohort |
| `ring-04` | `cell-07` / `prod-r04-c07-gke-01`; `cell-08` / `prod-r04-c08-gke-01` | Final cohort |

The four lower-environment cluster IDs are `dev-r01-c01-gke-01`,
`stage-r01-c01-gke-01`, `uat-r01-c01-gke-01`, and
`uat-r01-c02-gke-01`. Together with the eight production IDs above, these are
the exact 12 initial cluster-registration identifiers shared by Terraform and
GitOps.

The nominal limit is 25 customers per cell. Contract value, compliance requirements, resource profile, and blast-radius tolerance influence placement; premium or regulated customers may receive lower-density or dedicated capacity. A cell starts with one cluster but the GitOps hierarchy supports multiple cluster references. Customers are not automatically moved between cells in the initial implementation.

All four environment types are supported. A production customer does not receive dev, stage, and UAT workloads automatically; those placements are instantiated only where required.

### Environment implementation coverage

| Environment | Checked-in infrastructure and placement example |
|---|---|
| Dev | Environment foundation, independent PostgreSQL MIG root, `dev-r01-c01-gke-01`, ring/cell GitOps hierarchy, and an on-demand edge placeholder |
| Stage | Environment foundation, independent PostgreSQL MIG root, `stage-r01-c01-gke-01`, ring/cell GitOps hierarchy, and an on-demand edge placeholder |
| UAT | Environment foundation, independent PostgreSQL MIG root, two GKE/cell roots, ring/cell GitOps hierarchy, and an on-demand edge placeholder |
| Production | Environment foundation, independent PostgreSQL MIG root, eight GKE/cell roots, four complete rings, and the integrated Cloud Run/edge/mesh/customer-product example |

The full three-runtime request and deployment flow is expanded in production
to avoid duplicating synthetic manifests 12 times. Dev, stage, and UAT use the
same root/module and GitOps contracts when a lower-environment customer
placement is requested. Their checked-in edge placeholders are not represented
as already deployed Cloud Run services.

## Runtime placement

### Cloud Run frontend

Each environment/cell/product has a Cloud Run frontend service. Tagged immutable revisions provide version cohorts. An external Application Load Balancer examines the customer-specific `Host` header and selects a cohort backend service, which points through a serverless NEG to the service tag. Host rules are grouped by `environment + cell + product + revision tag`; they are not duplicated when multiple customers have the same destination.

Direct VPC egress connects the frontend to
`mesh-gateway.<cell>.<environment>.<private-zone>`. A private ExternalDNS
instance in that workload cluster maps the name to the internal
`cell-gateway` LoadBalancer. Istio `Gateway` `cell-internal` retains the
customer host and matches `/product-a/api`; the VirtualService then targets
the Helm v2 Service DNS
`<customer>-<product>.<customer>.svc.cluster.local`. Unknown public hosts go to
an error backend rather than a customer service. This entire request path is
represented as desired state and cross-rendered locally, but has not been
smoke-tested in GCP.

Cloud DNS is authoritative. Public ExternalDNS runs in platform GKE and
reconciles wildcard product records in the Terraform-owned public zone;
private ExternalDNS runs in every workload cluster and reconciles only its
gateway Service in the Terraform-owned private zone. Both use the exact KSA
`external-dns/external-dns`, with Terraform-owned Workload Identity bindings.
The desired-state examples use Config Connector for the reserved global
address, forwarding rule, target proxy, URL map, Cloud Run services, backends,
and serverless NEGs. The GCP-managed Certificate Manager map is a bounded
external prerequisite.

Production edge bootstrap is fail-closed and two-phase. The operator supplies
only the complete Certificate Manager map reference. Phase one validates that
reference against the edge project, marks the deterministic production edge
owner `edge-address-ready=false`, and permits the infrastructure Application
to reconcile the global address and other edge resources. The protected
bootstrap waits for `ComputeAddress/prod-products` to report `Ready`, reads its
`.status.address`, and passes that status-derived address through a renderer
that rejects documentation, private, shared, loopback, link-local, multicast,
and reserved IPv4 ranges. Only phase two sets `edge-address-ready=true`, which
selects the separate DNS Application. No IP address is accepted from the
operator or from a checked-in fallback.

### GKE backend

GKE is Standard. Nodes are private; the control-plane endpoint is public but
restricted with authorized networks. Terraform creates one small managed
`karpenter-bootstrap` node pool tainted
`platform.example.com/bootstrap=true:NoSchedule`. The Karpenter controller
selects that pool and tolerates that exact taint. All services deployed by the
platform—including product workloads, Istio control plane/gateway,
ExternalDNS, runner pools, observability, and other add-ons—select
Karpenter-managed application capacity.

Karpenter uses bounded `NodePool` and `GCENodeClass` resources, explicit node and controller identities, private networking, disruption budgets, and consolidation windows. The community GCP provider is version-pinned and promoted through rings. GKE NAP/ComputeClasses are a documented fallback, not a concurrent autoscaler.

Each customer has a namespace. The release boundary is one Argo CD Application and Helm release per customer-product. `ResourceQuota`, `LimitRange`, pod requests/limits, Karpenter limits, Cloud Run concurrency/max instances, PostgreSQL connection controls, and cell capacity are the main noisy-neighbour controls.

### PostgreSQL stateful MIG

Every environment has an independent PostgreSQL cluster: one intended primary and one asynchronous replica in a regional stateful MIG. All customers in that environment share the cluster, but every customer has a separate database; products use separate roles/schemas where needed. There is no live database sharing across environments.

Packer creates the boot image with PostgreSQL packages, hardening, agents,
empty directories, templates, and `/etc/platform/image-build.json`. It runs
from the VPC-connected `runner-packer/packer-runner` pool and reaches a private
builder through the platform subnet; Cloud NAT supplies package egress. The
image contains no data, secret, role, or customer database. Terraform consumes
the exact immutable image self-link, creates the private instance template,
target-size-two regional MIG, and `postgres-data` persistent disks with delete
rule `NEVER`. The runtime path is exactly
`/dev/disk/by-id/google-postgres-data`.

Terraform separates the same-environment primary-subnet replication CIDRs from
the GKE pod client CIDRs and targets the MIG with SSH/5432 firewall rules. MIG
updates are `OPPORTUNISTIC` with `RECREATE`: the protected merge workflow
identifies the replica from PostgreSQL recovery state, replaces it first,
validates runtime configuration, performs a controlled promotion, then replaces
and reseeds the former primary. Runtime Ansible configures physical
asynchronous replication, maintains the stable private writer record
`postgresql-primary.<environment>.<private-zone>`, and implements target-bound
failover, endpoint recovery, and fenced former-primary reseed. This ordering is
automatic after an approved image/database change; a failure stops downstream
verification.

This is deliberately not an automatic-HA design. The image-rollout sequence is automated, but there is no health-triggered primary election; the database remains an environment-wide failure domain.

## GitOps and deployment model

The central Argo CD instance runs in platform GKE. The automatic protected
post-merge workflow—not Terraform—installs or reconciles Argo CD and one Config Connector operator on
the platform cluster, creates a namespaced `ConfigConnectorContext` there for
each active cell and environment-edge identity, registers workload clusters with short-lived
credentials, passes a live-interface gate, and only then seeds the root
Application. Workload clusters do not install Config Connector.

The live non-secret Terraform-to-GitOps interface is the label/annotation
metadata on bootstrap-owned Argo cluster Secrets. ApplicationSets consume
those annotations for project, region, GSA, VPC, DNS, runner, and placement
values. Checked-in `interface-values` and `cluster-reference` ConfigMaps and
renderer outputs are synthetic/audit fixtures excluded from live
Kustomizations; the bootstrap never applies them. Cluster credentials, tokens,
CA payloads, and kubeconfigs are neither Terraform outputs nor Git artifacts.

The apps-of-apps-of-apps chain is:

```text
root Application
  -> environment Application
    -> ring Application
      -> cell Application/ApplicationSet
        -> cluster applications selected by labels
          -> customer baseline
            -> customer-product Helm Application
```

The repository uses one protected `main` branch and ring directories rather than long-lived ring branches. Registered clusters carry environment, ring, cell, cluster-ID, and role labels. PR approval is the release gate; merge automatically reconciles the intended revision and verifies Argo/GKE/Cloud Run health. Sync waves order prerequisites within an application.

Config Connector in platform GKE owns Cloud Run and edge routing desired
state through namespaced contexts. ExternalDNS owns application/gateway DNS
records but not Terraform's zones. Helm v2 owns GKE product resources and
publishes the exact `<customer>-<product>` Service. Terraform owns projects,
network, zones, clusters, foundational IAM/firewalls, and MIGs. Runtime Ansible
owns database runtime state and the stable writer record. See
[Decisions and limitations](decisions/architecture-decisions.md) for the full
tool boundary.

## Shared runners and identities

Ephemeral runner pools live on Karpenter-managed nodes in platform GKE and are
separated into `runner-terraform`, `runner-packer`,
`runner-ansible-nonprod`, `runner-ansible-prod`, and `runner-general`.
Checked-in desired state supplies separate namespaces, exact workflow labels,
KSAs, ResourceQuotas, and bounded replicas. Terraform binds the bootstrap,
Packer, and two Ansible KSAs to the published GSAs; the two Ansible pools
intentionally share the Ansible GSA while remaining separate trust/approval
boundaries. NetworkPolicy enforcement and production secret sealing remain
deferred. Production jobs require protected environments restricted to
`main`; PR approval is the human gate and there is no post-merge approval. The
Actions Runner Controller GitHub App Secret is an external protected
prerequisite.

GitHub-to-GCP federation is purpose-scoped rather than repository-wide. The
shared provider admits exactly six workflow/environment tuples:
`terraform-plan`, `terraform-apply`, `packer-image-build`, `platform-bootstrap`,
`ansible-nonproduction`, and `ansible-production`. Every tuple requires the
exact repository, allowed ref, `workflow_ref`, and environment-bearing
subject. Plan accepts only internal PR merge refs targeting `main`; all
mutation workflows require `refs/heads/main`. Each privileged GSA binds only
its exact subject principal. A
repository-wide `principalSet` and cross-purpose GSA impersonation are
rejected. Branch/environment protection and an actual OIDC token exchange are
external authenticated checks.

Before these six steady-state identities exist, external bootstrap trust is
purpose-separated: a read-only GSA admits only trusted internal
`authenticated-plan.yml` PRs through `terraform-bootstrap-plan`, while a
mutation GSA admits only `platform-rollout.yml` on `main` through
`terraform-bootstrap`. The first credentialed plan is rendered to JSON and
OPA-evaluated; it is not skipped.

Terraform publishes each purpose under `github_workload_identity_subjects` as
the exact object `{identity, environment, workflow_ref, ref, subject,
principal}`. These jobs invoke ordinary workflows directly, so a
`job_workflow_ref`-only assertion is deliberately rejected; that claim belongs
to reusable-workflow jobs.

The Ansible runner reaches MIG members only by private Shared VPC IP. Before
inventory it sets `GCP_PROJECT_ID`, `GCP_ENVIRONMENT`, and `GCP_DB_CLUSTER`.
The dynamic inventory filters the stable `environment`,
`component=postgresql`, and `db_cluster` labels, and composes
`postgresql_node_id` from the exact unique GCE managed-instance name. The live
PostgreSQL role is discovered with `pg_is_in_recovery()` rather than a mutable
primary label.

## Diagrams

- [GKE](diagrams/gke-architecture.md)
- [Cloud Run](diagrams/cloud-run-architecture.md)
- [PostgreSQL MIG](diagrams/postgresql-mig-architecture.md)

## Implemented versus documented-only

Implemented repository artifacts include Terraform/Packer/Ansible/Helm/OPA
code, protected workflow definitions, GitOps desired state, fixtures, and
local verification commands. Local evidence consists of static inspection,
synthetic fixtures, chart/Kustomize rendering, policy tests, and
backend-disabled Terraform validation. No authenticated plan, Terraform apply,
Packer build, cluster bootstrap/registration, DNS mutation, database operation,
or other GCP reconciliation was executed.

Documented-only scope includes automatic PostgreSQL election/HA; backup and snapshot automation; major upgrade automation; customer cell migration automation; request authentication; Cloud Armor; workload mTLS/authorization; sidecar injection; NetworkPolicy enforcement; and a production sealed/external-secret lifecycle.
