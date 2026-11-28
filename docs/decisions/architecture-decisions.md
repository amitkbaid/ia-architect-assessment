# Architecture decisions and limitations

## Accepted decisions

| Area | Decision |
|---|---|
| Tenancy boundary | Project per environment, not project per customer. Customer isolation is implemented with cells, clusters/namespaces, identities, capacity controls, and routing boundaries. |
| Network | One Shared VPC host project with non-overlapping platform/dev/stage/UAT/prod subnets, GKE secondary ranges, and Cloud NAT. Future VPN/Interconnect terminates in the network project. |
| Platform | A separate platform project hosts the state bucket, platform GKE, Argo CD, Config Connector, ExternalDNS, observability/artifact services, and isolated runner pools. |
| Cells/rings | About 25 production customers per cell; eight initial production cells; two cells per ring; four ordered rings. Lower environments reproduce the model at smaller scale and on demand. |
| GKE | Standard, private nodes, public authorized control-plane endpoint, managed bootstrap pool for Karpenter, and Karpenter-managed nodes for every deployed service. |
| Cloud Run | Frontend service per environment/cell/product; immutable tagged revision cohorts; host routing grouped by environment/cell/product/tag. |
| Backend path | Cloud Run Direct VPC egress -> cell internal load balancer -> mesh gateway -> host/path-routed customer-product backend. |
| Database | One PostgreSQL cluster per environment in a target-size-two regional stateful MIG; separate database per customer; product roles/schemas. |
| Image lifecycle | Packer + build-time Ansible produces an immutable image; Terraform consumes its exact self-link; runtime Ansible configures disks, topology, replication, and customer databases. |
| GitOps | Central multi-cluster Argo CD, apps-of-apps-of-apps hierarchy, one protected main branch, ring directories, cluster label generators, and Config Connector/ExternalDNS ownership. Config Connector runs only in platform GKE, with Terraform-derived namespaced contexts for cells and environment edge applications. |
| Helm | Shared library plus thin product charts; one release per customer-product; immutable digest and five-layer values hierarchy. |
| Terraform | Directory-mirrored GCS state prefixes; roots may read minimal upstream state outputs; modules never read remote state; minimal human-editable tfvars. |
| Bootstrap | An idempotent platform bootstrap pipeline installs controllers, registers clusters, merges non-secret metadata into bootstrap-owned Argo cluster Secrets, and seeds the root app. Terraform does not manage Argo cluster secrets. |
| Policy | Internal PRs run authenticated Terraform plan -> JSON -> OPA. A merge to `main` re-plans against current state, repeats OPA, and applies that exact main-branch plan through the protected pipeline. Mandatory unknown values fail closed. |
| Runners | Central ephemeral pools separated by function and production trust boundary, using short-lived identity rather than service-account keys. GitHub WIF trust is bound to six purpose-scoped workflow/ref/environment subjects; PR plan trust cannot impersonate the main apply identity and repository-wide principal sets are forbidden. The checked-in pools have bounded replicas/quotas and run on Karpenter capacity; their GitHub App secret is an external protected prerequisite. |
| DNS/TLS | Cloud DNS + ExternalDNS wildcard records; managed certificates through a prerequisite GCP Certificate Manager map. A two-phase protected bootstrap accepts only the map reference, waits for a Ready `ComputeAddress`, validates `.status.address`, and enables DNS only through `edge-address-ready=true`. |

## Tool ownership

| Owner | Owns |
|---|---|
| Terraform | Organization/folders/projects/APIs, state bucket, Shared VPC/NAT, GKE foundations/bootstrap pool, stateful MIG/disks, foundational identities and IAM |
| Packer | Immutable GCE image build and manifest |
| Build-time Ansible | OS hardening, PostgreSQL packages, agents, directories, templates, image marker |
| Runtime Ansible | Data disk, PostgreSQL runtime configuration, replication, customer DBs/roles, maintenance, and pipeline-orchestrated controlled failover/reseed |
| Argo CD | Applications/ApplicationSets, environment/ring/cell hierarchy, cluster add-ons, customer/product desired state |
| Config Connector | Cloud Run and application load-balancer routing desired state |
| ExternalDNS | Cloud DNS record reconciliation |
| Helm | Namespaced GKE product workload packaging |
| OPA | Terraform plan policy gate |
| Bootstrap pipeline | Initial controller installation, Terraform-derived cell/edge Config Connector contexts, short-lived cluster registration, status-derived two-phase edge metadata, and root-app seed |

## Explicit limitations and future hardening

The following are not claimed as implemented:

- Automatic PostgreSQL health election or a full HA data tier. Image rollouts automate a controlled replica-first failover, but an unrelated primary failure is not automatically remediated and the environment-wide cluster is a broad failure domain.
- Backup/restore automation. Persistent Disk snapshots and optional `pg_dump` to GCS are appendix recommendations, not assignment implementation.
- Automated major PostgreSQL upgrades.
- Automated customer movement between cells.
- Request authentication and authorization at the edge.
- Cloud Armor.
- Workload mTLS and mesh authorization policy.
- Automatic sidecar injection.
- NetworkPolicy enforcement.
- Production sealed-secret/external-secret lifecycle. Manifests use secret references only.

These security controls are not described as noisy-neighbour controls. Noisy-neighbour protection instead comes from cell capacity, namespace quota/limits, pod requests/limits, Karpenter capacity ceilings, Cloud Run concurrency/max instances, and database connection governance.

The community Karpenter GCP provider is version-pinned and must pass ring promotion before production use. GKE NAP/ComputeClasses are the fallback design if it is rejected; the two do not run concurrently.

## Data-sharing boundary

Production data may move only to the same customer's UAT database through an approved `pg_dump -> mask -> GCS -> pg_restore` workflow. There is no live cross-environment replication or connection. Dev and stage use synthetic or independently generated data.
