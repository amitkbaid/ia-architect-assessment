# Implementation Plan

## Coordination model

The main session is the coordinator and sole writer for shared contracts. Work runs in waves because the available concurrency allows three workers plus the coordinator. Every file has one write owner. Workers must read the repository `AGENTS.md` and their section below before editing.

## Workstreams and ownership

| Workstream / named owner | Scope and owned paths | Checkpoint | Prerequisites and accepted handoffs | Required handoff artifacts | Acceptance checks |
|---|---|---|---|---|---|
| Coordination - `main-coordinator` | Coordination only: `AGENTS.md`, `docs/implementation-plan.md`, `docs/prompt-log.md`, `docs/interfaces/**` | Coordinator status remains in the plan/prompt log | Assignment and approved discussion; image, Terraform-to-GitOps/Helm, and Terraform-to-OPA contracts accepted | Validation-command contract and final deliverable ledger | All deliverables accounted for; cross-consumer interfaces accepted and revalidated |
| Terraform - `/root/terraform_agent` (complete) | GCP foundations/runtimes: `terraform/**`, `examples/terraform/**` | `docs/workstreams/terraform.md` | Approved project/network/state/root design; accepted `image-contract.md`; accepted downstream contracts | GKE output contract for Helm/GitOps; stable Terraform resource mapping for OPA; exact MIG image input | Format and backend-disabled init/validate passed for all 30 modules/roots; runnable examples; no module remote state; minimal tfvars |
| Ansible - `/root/ansible_agent` (complete) | Image/runtime database configuration: `ansible/**` | `docs/workstreams/ansible.md` | Approved database lifecycle; accepted image contract including GCE-instance-name identity | Build-time playbook for Packer; runtime playbooks/inventory contract for MIG; runner trigger contract | All 28 YAML files and synthetic identity checks passed; native syntax/lint remains a recorded tool gap |
| Packer - `/root/packer_agent` (complete) | Immutable GCE PostgreSQL image: `packer/**` | `docs/workstreams/packer.md` | Accepted Ansible build-time handoff and image contract | Immutable GCE image artifact reference and manifest format consumed by Terraform | Shell/JSON/extractor/safety checks passed; native Packer validation remains a recorded tool gap |
| GitOps and cell/ring deployment - `/root/gitops_agent` (complete; repaired) | Argo/KCC/Karpenter/ExternalDNS: `gitops/**` | `docs/workstreams/gitops.md` | Accepted `terraform-gitops-helm.md` v2; Helm service contract v2; central Config Connector placement | Apps-of-apps hierarchy; live Argo cluster-Secret interface; ring/cell labels; Karpenter, mesh, Config Connector, ExternalDNS, Cloud Run/edge, runner examples | `gitops/verify.sh` passed; 151 YAML docs parsed; 48 Kustomizations built; Helm/Karpenter renders and placement/capacity/cohort/live-interface negatives passed |
| Helm - `/root/helm_agent` (complete) | Product/library charts and examples: `helm/**` | `docs/workstreams/helm.md` | Accepted `terraform-gitops-helm.md`; accepted `helm-gitops-pipeline.md` | Library/product chart contract and two-customer immutable-version examples | `helm/verify.sh`; Helm lint/template/schema; customer 201 and 202 have distinct immutable versions/config |
| OPA - `/root/opa_agent` (complete) | Terraform-plan policy: `policy/**` | `docs/workstreams/opa.md` | Accepted `terraform-opa.md` | Rego package, fixtures, test/evaluation command with deny exit behavior | Shell/JSON/fixture structure passed; native OPA allow/deny/unknown execution remains a recorded tool gap |
| Pipeline automation - `main-coordinator` (superseding revision) | Full PR-to-rollout orchestration: `.github/**`, `scripts/**`, `.gitignore`, `automation/**` | `docs/workstreams/pipeline.md` | Accepted image/runtime v2, Terraform/GitOps/Helm v2, Terraform/OPA, live GitOps interfaces, and administrator-created initial GitHub/GCP trust | Credential-free plus first-bootstrap and steady-state authenticated PR plans; enforced `bootstrap -> organization -> networking -> platform-foundation -> infrastructure -> gitops -> full` staging; automatic exact-plan apply, GitOps, environment-separated MIG/Ansible, onboarding, content-bound data refresh, authoritative target checks, and external request-path verification | No manual dispatch; first plan invokes OPA; phase-transition/root/path rejection tests; event/dependency/handoff/failure tests; live jobs remain GCP-unverified |
| Diagrams - `/root/diagrams_agent` (complete; repaired) | Three runtime diagrams: `docs/diagrams/**` | `docs/workstreams/diagrams.md` | Final Terraform/GitOps/Helm/Ansible/Packer/Pipeline handoffs | Separate GKE, Cloud Run, and MIG diagrams with explicit desired-state, cloud-unverified, prerequisite, and deferred-control categories | Structural/ID/resource-name/12-cluster checks passed; Mermaid rendering remains a recorded local tool gap |
| Documentation automation revision - `main-coordinator` | User-facing automation updates: `README.md`, `docs/architecture.md`, `docs/setup.md`, `docs/operations/**`, `docs/decisions/**`, `docs/verification.md`, `docs/deployment-guide.md`, generated PDF | Coordinator records evidence in prompt log and plan | Integrated automatic workflow and local validation evidence | Git-change-first instructions for bootstrap, runtime release, onboarding, rollback, and same-customer data sharing; minimum external prerequisites | Link/path/safety checks, local suite, PDF text and visual inspection; cloud-backed execution remains explicitly unverified |
| Independent validation - `/root/independent_validation_agent` (complete baseline) | Execute local checks and trace cross-tool handoffs; owns only `docs/validation/independent-validation.md` | `docs/workstreams/independent-validation.md` | Prior integrated snapshot `1e11e4dcb76ccef908d936f412eb75aa301c7cce26b5fffd51260ed7562d559a`; assignment, approved design, accepted contracts, completed checkpoints | Exact baseline command/evidence ledger for Ansible, Terraform, OPA, Packer, Helm, GitOps, Pipeline, WIF, edge, prompt log, and public safety | Baseline snapshot reproduced; current automatic-rollout delta is covered by coordinator checks and the targeted fresh re-review below |
| Independent read-only review - `/root/independent_review_agent` (complete; clean local scope) | Requirements/design/security/automatic-rollout review; owns only `docs/review/independent-review.md` | `docs/workstreams/independent-review.md` | Current source snapshot below, assignment, approved design, plan, contracts, checkpoints, and validation evidence | PR-to-verified-rollout mapping plus disposition of runtime triggers, runner separation, target binding, central Argo, completion idempotency, multi-product refresh, product-specific smoke verification, first-bootstrap gating, phase ordering, and deleted requests | Grouped-foundation deadlock, unenforced ordering, and premature steady-identity use are closed; focused Bash/YAML/root/Pipeline/safety checks pass; no residual local/static finding; cloud behavior remains unverified |

## Agreed implementation scope

### Terraform

- Local-state bootstrap creates/initializes the platform project context, protected GCS state bucket, and automation identities, then supports state migration.
- Root structure mirrors GCS state prefixes: bootstrap, organization, Shared VPC networking, platform foundation/GKE, and per-environment foundation/database/cell roots.
- Environment service projects attach to one Shared VPC host project. Non-overlapping environment subnets, secondary GKE ranges, Cloud Router/NAT, and future VPN placement are represented.
- GKE Standard clusters use private nodes, a public authorized control-plane endpoint, and a small managed bootstrap node pool.
- PostgreSQL uses a two-instance regional stateful MIG with separate boot/stateful data disks and an exact custom-image reference.
- Community modules are pinned. Direct resources are permitted for unsupported stateful MIG features.
- Root examples may consume upstream remote-state outputs; modules receive explicit values only.

### Image and database lifecycle contract gate

Terraform, Ansible, and Packer must agree on this contract before dependent wiring:

- Baked: PostgreSQL packages, OS hardening, guest/observability agents, directories, and configuration templates; no data, credentials, node role, or customer database.
- Runtime: data-disk mount/initialization, primary/replica configuration, physical asynchronous streaming replication, customer databases/roles, minor maintenance ordering, and pipeline-orchestrated controlled failover/reseed.
- Artifact: immutable full GCE image self-link (or equivalent canonical project/global/image name) from a Packer manifest. Terraform consumes the exact image, never a moving family for production.
- Discovery: stable project/region/instance labels; runtime role is discovered with PostgreSQL recovery state rather than a mutable primary label.

### GitOps, cells, and rings

- Root app -> environment -> ring -> cell -> cluster -> customer -> product.
- Dev and stage begin with 1-2 cells/clusters, UAT with 2-4, and production with eight initial cells/clusters for roughly 25 customers per cell and two cells per ring.
- Lower-environment placements are on demand; the platform supports dev/stage/uat/prod without preprovisioning every production customer in every lower environment.
- Central platform GKE runs Argo CD, Config Connector, ExternalDNS, observability, artifact services, and isolated runner pools.
- A bootstrap pipeline installs controllers, seeds the root app, and registers clusters without storing cluster credentials in Terraform state.
- Karpenter runs on the managed bootstrap pool. All deployed services use Karpenter-managed nodes. NodePool/GCENodeClass definitions include bounded capacity and disruption controls.
- Cloud Run frontends are per environment/cell/product. Hostnames are grouped by environment/cell/product/tag cohort and route through serverless NEGs. Direct VPC egress reaches a cell-specific internal GKE load balancer and mesh gateway using host/path routing.
- Cloud DNS records are reconciled by ExternalDNS. GCP Certificate Manager manages certificates. Config Connector/GitOps owns Cloud Run and load-balancer routing resources.

### Helm and customer lifecycle

- A shared library chart plus thin product charts; one Argo/Helm release per customer-product.
- Customer baseline owns namespace/quota/limit defaults and references future network/security hardening.
- Product values use immutable image digests and the hierarchy product -> environment -> ring -> cell -> customer-product.
- Synthetic examples demonstrate two customers on different versions/configuration.
- Customer onboarding is a reviewed GitOps placement plus a strict `automation/requests/onboarding/*.yaml` request. Merge automatically reconciles workload and database state; Terraform is involved only when capacity expansion is needed.

### OPA and pipeline

- Pull requests run `validate -> plan -out -> show -json -> OPA` against current remote state. After merge, the protected main workflow re-plans from the merged revision/current state, runs OPA again, and applies that exact new binary plan. PR plans are review evidence and are never reused after merge.
- Public PR checks are credential-free and use formatting, validation, linting, policy unit tests, sanitized fixtures, Helm rendering, and GitOps validation.
- Real plans, state, credentials, kubeconfigs, and customer data never enter public artifacts.

### Documentation-only decisions (not initial implementation)

- The shared PostgreSQL cluster is deliberately not an automatic-HA design. Failover is manual; backup/snapshot/restore and major-upgrade procedures are appendix/runbook guidance.
- Production-to-UAT dump/mask/GCS/restore is the only approved production-data sharing flow. It is declared under `automation/requests/data-refresh/` and runs automatically after merge; dev/stage use synthetic or independent data.
- Customer movement between cells is a future two-phase runbook, not active automation.
- Request authentication, Cloud Armor, workload mTLS/authz, sidecar injection, NetworkPolicy enforcement, and production secret sealing/external-secret lifecycle are future hardening.
- GKE NAP/ComputeClasses are the fallback architecture if the community Karpenter GCP provider is rejected; they do not run concurrently.

## Dependency waves

1. **Wave 1:** Terraform, Ansible, and Packer start independent scaffolding and produce the image contract. The coordinator accepts the contract.
2. **Wave 2:** Terraform completes GKE/OPA handoffs; GitOps, Helm, and OPA start as soon as their specific inputs are accepted. Packer wires accepted Ansible content.
3. **Wave 3:** Pipeline consumes final validation commands. Diagrams and documentation reconcile all integrated artifacts.
4. **Integration:** Coordinator runs available checks, resolves interfaces, updates the prompt log, and produces the deliverable/verification ledger.
5. **Independent validation/review:** Two fresh read-only agents validate the same integrated snapshot. The coordinator routes accepted fixes to original owners, reruns affected checks, requests independent re-review, and finalizes submission evidence without publishing.

## Independent re-review snapshot

The final stable source snapshot is
`eca53e88361eda4708faa64f89a6a1550c90866a41a26e49e48db77382eed210`.
It is reproduced with:

```bash
find . -type f \
  -not -path './.git/*' \
  -not -path './.terraform/*' \
  -not -path '*/.terraform/*' \
  -not -path './docs/workstreams/*' \
  -not -path './docs/prompt-log.md' \
  -not -path './docs/implementation-plan.md' \
  -not -path './docs/validation/*' \
  -not -path './docs/review/*' \
  -not -path './tmp/*' \
  -not -path './helm/charts/product-backend/charts/*' \
  -print0 | sort -z | xargs -0 shasum -a 256 | shasum -a 256
```

Mutable coordination, checkpoint, validation, and review evidence is excluded.
The locally generated Helm dependency archive is also excluded because
`helm dependency build` rewrites gzip/tar metadata on every validation run;
its source chart, dependency lock, and rendered output checks remain included.
All implementation sources, workflows, scripts, policies, user-facing
documentation, and diagrams are included. The coordinator reproduced this
hash before and after `scripts/validate.sh`.

## Material details that remain parameters

Regions, CIDRs, project IDs, billing/organization IDs, machine types, repository URLs, and real domain names remain variables with documentation-safe examples. No one may invent production identifiers or credentials.
