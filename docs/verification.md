# Verification and evidence

## Local checks

| Area | Command | Needs GCP? | Expected result |
|---|---|---:|---|
| Repository | `scripts/validate.sh` | No | Runs available component checks; reports missing tools separately from failures |
| Pipeline contracts | `bash scripts/ci/validate-pipeline.sh` | No | Lifecycle/onboarding, runtime-Ansible triggers, environment runner split, central-Argo refresh, request digest, deleted-request behavior, exact WIF, Action pin, and edge allow/deny cases pass |
| First bootstrap/staging | `bash scripts/ci/validate-terraform-root-selection.sh` plus Pipeline contracts | No | First PR calls the credentialed bootstrap plan/OPA entrypoint; each prerequisite phase selects one exact root; skips, regressions, and out-of-phase files fail |
| Terraform format | `terraform fmt -check -recursive terraform examples/terraform` | No | All Terraform/examples formatted |
| Terraform schema | `terraform -chdir=<root> init -backend=false && terraform -chdir=<root> validate` | No, but downloads dependencies | Root/module validates without reading GCS state |
| Ansible | `ANSIBLE_CONFIG=ansible/ansible.cfg ansible-playbook -i ansible/inventories/synthetic/hosts.yml <playbook> --syntax-check` and `ansible-lint ansible` | No | All eight syntax checks pass; pinned production lint reports 0 failures/0 warnings on 44 files |
| Packer | `(cd packer/postgresql && packer init . && packer fmt -check . && packer validate -syntax-only -var-file=example.pkrvars.hcl .)` | No, but downloads plugins | Template is formatted and valid; no builder starts |
| Image handoff | `packer/postgresql/scripts/read-image-reference.sh packer/postgresql/examples/packer-manifest.example.json` | No | Prints exact immutable image self-link |
| Helm | `bash helm/verify.sh` | No | Both customers render with distinct digests/config; negative schema cases fail |
| OPA tests | `opa test policy/guardrails.rego policy/guardrails_test.rego --verbose` | No | Unit tests pass |
| OPA fixtures | `policy/bin/evaluate.sh policy/fixtures/allow.json` and negated deny/unknown commands | No | Allow is zero; deny and unknown are non-zero |
| GitOps | `bash gitops/verify.sh` plus Kustomize renders | No | Desired state and Helm/mesh/placement contracts pass; four invalid placement/cohort fixtures fail |
| Config Connector contexts | `ruby scripts/ci/validate-kcc-contexts.rb` | No | Cell and environment-edge contexts render from synthetic Terraform outputs; ambiguous identity fails |
| Edge bootstrap | `ruby scripts/ci/validate-edge-bootstrap.rb` | No | Phase one has no address/DNS; phase two accepts only a status-shaped public address and rejects operator/documentation/private/reserved inputs |
| WIF boundaries | `ruby scripts/ci/validate-wif-boundaries.rb` | No | Six purpose-scoped PR-plan/main-mutation subjects pass; wrong and cross-purpose combinations fail |
| Action pins | `ruby scripts/ci/validate-actions-pins.rb` | No | Every third-party workflow action uses a full 40-character commit SHA |
| Diagrams | Structural scan recorded in `docs/workstreams/diagrams.md` | No | One graph and balanced fence pair per file; subgraph/end counts Cloud Run 9/9, GKE 9/9, MIG 8/8; no duplicate explicit IDs, conflict markers, or trailing whitespace; Terraform/GitOps 12-cluster sets match. A real render was unavailable because no local Mermaid CLI or cached renderer image existed. |

Tool absence is a local limitation, not evidence that a check passed. The workstream checkpoints under `docs/workstreams/` record exactly which tools and checks were available during implementation.

On the final automatic-rollout reconciliation, `scripts/validate.sh` passed public
safety; protected database lifecycle/onboarding allow and deny cases; central
Config Connector cell/edge context coverage and ambiguity rejection; two-phase
edge allow/deny cases; exact-subject WIF allow/deny cases; immutable Action-pin
checks; Bash syntax for 30 scripts; Ruby/Psych parsing of 199 YAML files; JSON
parsing; Terraform formatting; Helm v2 positive and negative cases; 49
Kustomization renders; one GitOps chart; all GitOps placement/cohort/mesh
checks and four negative fixtures; live-interface metadata/consumer checks;
the Karpenter taint/toleration assertion; runner labels; and ExternalDNS
identity/fixture exclusion. ShellCheck, Ansible, Packer, and OPA were
unavailable in that integrated run. A separate registry-enabled,
backend-disabled Terraform run validated all 30 configurations. Separately,
pinned `ansible-core==2.17.7` passed syntax checks for
all eight playbooks and `ansible-lint==24.10.0` reported 0 failures and 0
warnings across 44 files. Owner checkpoints also record successful
backend-disabled validation of all 30 Terraform targets, official Packer
syntax validation, and official OPA tests. A native tool skip is not itself a
pass. None of these results is an authenticated GCP plan or cloud-backed
execution.

## Authenticated checks

These require short-lived GCP credentials in protected jobs and were not run during local implementation:

- Read GCS backend state, refresh data sources/resources, and create an authoritative Terraform plan.
- Verify project/folder/API/IAM changes and custom Karpenter controller permissions against GCP.
- Exchange real GitHub OIDC tokens for all six purpose-scoped workflow/ref/environment subjects and prove PR/main protected-environment enforcement and cross-purpose denial.
- Build/publish the GCE image and confirm the manifest references the published immutable image.
- Reconcile Config Connector resources, ExternalDNS records, Certificate Manager resources, Cloud Run tags, serverless NEGs, and load-balancer routing.
- Verify the prerequisite managed Certificate Manager map; reconcile phase-one edge infrastructure; observe a Ready `ComputeAddress`; read and validate `.status.address`; merge phase-two metadata; and prove DNS appears only after readiness. The operator never supplies the address.
- Register clusters and expand Argo CD ApplicationSets against real cluster labels.
- Install the central Config Connector controller, apply its Terraform-derived cell/edge contexts, and prove reconciliation under the intended GSA identities.
- Admit Helm/Karpenter/mesh CRDs and provision private Karpenter nodes.
- Reach PostgreSQL MIG instances by private IP and validate disk initialization, replication, pipeline-controlled failover/reseed, and exact-template convergence.
- Merge a protected onboarding request and prove the environment-selected runner creates the database/role/schema only on the discovered writer.
- Merge a prod-to-UAT request and prove protected-interface target binding, separate central-Argo/UAT contexts, every customer product app is paused/recovered around the shared-database restore, masking assertion, protected transfer, and digest-bound retry safety.
- Resolve real customer hostnames and prove HTTPS/TLS, load-balancer host routing, Cloud Run revision, Direct VPC/mesh forwarding, and each hostname's derived `/<product>/api/health` GKE backend path.

## Authenticated Terraform/OPA gate

The protected plan job runs the root-specific validate command, then:

```bash
terraform plan -out=tfplan
terraform show -json tfplan > tfplan.json
policy/bin/evaluate.sh tfplan.json
```

OPA checks the accepted controls: private GKE nodes with public/restricted control-plane behavior, the fixed `karpenter-bootstrap` pool, exact-size-two PostgreSQL MIG, stateful disk delete rule `NEVER`, redistribution disabled, no PostgreSQL external NIC access config, exact image reference, protected/versioned state bucket, and IAM primitive-role/wildcard-member restrictions. Mandatory unknown values fail closed.

The PR binary plan and JSON stay in protected short-lived storage and are not
public artifacts. After merge, `platform-rollout.yml` creates a fresh plan from
the merged revision/current state, evaluates it with OPA, persists its
evidence, and applies that exact main-branch binary. No workstation apply is
part of the supported path.

Before the protected state bucket exists, the first bootstrap PR plan is held
only in the ephemeral runner workspace, evaluated by OPA, and deleted during
cleanup. It is not skipped and is not uploaded to a public artifact. With a
phased rollout, organization, networking, platform foundation, and later layers each receive their own review plan
before merge. In a one-merge `full` bootstrap, downstream roots cannot be
planned before their state/project prerequisites exist, but every root is
still freshly planned and OPA-gated before its post-merge apply.

## Assignment deliverable ledger

| Deliverable | Evidence |
|---|---|
| Architecture design | `docs/architecture.md`, decision record, and operations docs |
| GKE diagram | `docs/diagrams/gke-architecture.md` |
| Cloud Run diagram | `docs/diagrams/cloud-run-architecture.md` |
| Instance Group diagram | `docs/diagrams/postgresql-mig-architecture.md` |
| Terraform | `terraform/` and synthetic examples under `examples/terraform/` |
| Helm | `helm/charts/` and two customer examples under `helm/examples/` |
| Shared runners/automation | `ansible/runbooks/shared-runner.md` and pipeline workflows/scripts |
| AI prompt log | `docs/prompt-log.md` |
| Public repository | Publication intentionally deferred until separately requested |
