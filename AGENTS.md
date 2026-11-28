# Repository Collaboration Rules

This repository implements the multi-tenant GCP platform described in the assignment brief and the approved design record. These rules apply to the main coordinator and every worker.

## Shared implementation rules

- Keep the repository safe for public publication: never commit credentials, Terraform state, plan binaries, plan JSON from a real environment, kubeconfigs, customer data, generated database passwords, or private endpoints.
- Do not run cloud-changing commands from a developer workstation or during local validation. PR review and merge to `main` are the final human actions in the normal rollout. `.github/workflows/platform-rollout.yml` must automatically start every applicable protected provision, deployment, operation, and verification stage; post-merge approvals, `workflow_dispatch`, and hand-run intermediate commands are forbidden.
- Pin Terraform providers/modules, Helm dependencies, GitHub Actions, Ansible collections, Packer plugins, and container images wherever the format supports it.
- Terraform reusable modules must not read remote state. Only deployable root configurations may read upstream root outputs. Root `terraform.tfvars` examples must contain only small, human-editable choices and no secrets or copied dependency outputs.
- Prefer the approved community Terraform modules. Use direct Google provider resources only when the community module does not expose an agreed capability, especially stateful MIG behavior.
- GKE is Standard: private nodes, public control-plane endpoint, authorized networks, a small managed bootstrap node pool for Karpenter, and application/platform services on Karpenter-managed nodes.
- Cloud Run, edge routing, Config Connector, ExternalDNS, Argo CD applications, Karpenter objects, and workload configuration follow GitOps ownership. Terraform owns the organization/project/network/cluster/MIG foundations and foundational edge primitives identified in the plan.
- Packer bakes immutable OS, PostgreSQL packages, hardening, agents, and configuration templates. Runtime Ansible owns data-disk initialization, PostgreSQL runtime configuration, replication, customer databases/roles, and pipeline-orchestrated controlled failover/reseed during MIG updates.
- Keep deferred controls explicitly documented rather than silently implementing them: request authentication, Cloud Armor, workload mTLS/authz, sidecar injection, NetworkPolicy enforcement, and production secret sealing/external-secret lifecycle.
- Examples use synthetic customer IDs and documentation-safe addresses only.

## Main coordinator responsibilities

The main agent owns coordination and integration rather than a worker implementation path. It must:

1. Maintain `AGENTS.md`, `docs/implementation-plan.md`, `docs/prompt-log.md`, and accepted interface contracts under `docs/interfaces/`.
2. Enforce single-writer ownership from the implementation plan.
3. Accept and record interface handoffs before starting dependent work.
4. Notify every affected consumer when an accepted interface changes and require revalidation.
5. Integrate worker results, resolve cross-workstream conflicts, and run repository-wide checks.
6. Keep publication out of scope until the user requests it; route completed automation through independent review before declaring it ready.

## Ownership and dependency gates

- A worker may edit only its owned paths. Changes outside those paths require coordinator approval and reassignment before editing.
- Shared interfaces are proposed by workers but written/accepted by the coordinator under `docs/interfaces/`.
- Terraform, Ansible, and Packer may build independent scaffolding in parallel. Packer must not wire its Ansible provisioner until the image-build playbook handoff is accepted. Terraform must not finalize the MIG image input example until the immutable image-reference handoff is accepted.
- Helm starts after the Terraform-to-Helm cluster interface is accepted.
- OPA starts after the Terraform resource-address and plan-mapping interface is accepted.
- Pipeline integration starts after validation commands and all consumed interfaces are accepted.
- Documentation and diagrams may start from the approved design, but must reconcile with the integrated implementation before completion.

## Worker reporting protocol

Every worker report must include:

- **Status:** completed, partial, or blocked.
- **Owned files changed:** exact paths.
- **Interfaces produced or consumed:** names and versions/fields.
- **Verification:** exact commands run and results.
- **Blockers:** missing decision, tool, dependency, or credential; distinguish local blockers from GCP-only verification.
- **Interface changes:** old and new contract plus every known consumer.
- **Handoff:** the smallest exact artifact another owner needs.

Report a blocker immediately when it prevents an interface handoff. Continue independent work that does not depend on the blocker.

## Workstream checkpoints and resume protocol

- Each worker is the exclusive writer for its assigned `docs/workstreams/<workstream>.md` checkpoint in addition to its implementation paths. The coordinator may create the initial stub but does not rewrite worker progress.
- Write the first checkpoint before continuing substantial work. Update it after an interface handoff, a meaningful verification run, a blocker, or completion.
- Keep checkpoints short and evidence-based: completed work, files changed, checks/results, blockers, and the next action. Do not report intended work as completed.
- After context compaction, interruption, reassignment, or resumption, reread this `AGENTS.md`, your section of `docs/implementation-plan.md`, your checkpoint, and every relevant accepted contract under `docs/interfaces/`. Inspect the current worktree, then continue from the next unfinished step rather than restarting or overwriting verified work.
- A reassigned worker must preserve the existing checkpoint history and add a brief reassignment note before changing implementation files.

## Verification expectations

- Terraform: `terraform fmt -check -recursive`; initialize/validate roots only where providers/modules are locally obtainable. Never use live backends or credentials for public checks.
- Ansible: YAML lint/syntax checks using localhost-safe inventories; roles must be idempotent by construction.
- Packer: `packer fmt -check` and `packer validate -syntax-only` or equivalent local validation.
- Helm: `helm lint`, schema validation, and `helm template` for both synthetic customers.
- OPA: unit tests plus allow, deny, and unknown-value fixtures; the documented evaluation command must return non-zero on deny.
- GitOps: render or schema-check Kustomize/Helm content without connecting to clusters.
- Diagrams: Mermaid files must render or parse successfully and agree with implementation names and ownership.
- Pipeline: lint workflow syntax where tooling is available. Local checks must not mutate cloud resources; protected GitHub workflows are the deployment boundary.

## Independent validation and review phase

- Independent validators and reviewers are read-only with respect to implementation paths. They may write only their assigned report and checkpoint paths from `docs/implementation-plan.md`.
- Both independent agents must use the coordinator-recorded baseline artifact snapshot. A later coordinator fix creates a new snapshot and requires only affected checks to be rerun.
- Findings must cite exact file paths and commands. Distinguish static inspection, synthetic fixtures, backend-disabled Terraform validation, authenticated Terraform plans, and cloud-backed execution.
- A reviewer must not fix its own finding. The coordinator routes accepted findings to the original owning workstream and sends material fixes back for independent re-review.
- Local validation must not run `terraform apply`, a real Packer build, cluster registration, deployment, DNS mutation, or any cloud-changing operation. It must statically prove the automatic triggers, dependency gates, protected handoffs, and absence of manual dispatches.

## Automatic rollout invariant

- Pull requests run credential-free checks; trusted same-repository pull requests additionally run an authenticated read/plan/OPA path. Before steady-state identities exist, an external read-only bootstrap-plan identity plans the bootstrap root or the single selected prerequisite root and evaluates the resulting plan JSON with OPA; it is distinct from the main-only mutation bootstrap identity.
- `automation/rollout-phase` supports the enforced first-install sequence `bootstrap -> organization -> networking -> platform-foundation -> infrastructure -> gitops -> full`; steady-state changes keep it at `full`. Skips and regressions fail closed.
- A push to `main` automatically re-plans the merged revision, evaluates OPA, and applies the exact saved plan before downstream deployment.
- Packer image, Terraform output, GitOps desired revision, onboarding request, and data-refresh request handoffs are machine-produced and fail closed when missing or inconsistent.
- Database/runtime reconciliation is environment-separated: dev, stage, and UAT use the protected nonproduction runner/environment; prod alone uses the production runner. Cross-environment data refresh is the only bounded production job that also reaches UAT.
- Operation request files are immutable execution records. Added or modified requests execute; deleting a request does not undo the completed operation.
- GitHub deployment environments used after merge have branch restrictions but no required reviewers. Branch protection and PR approval are the sole routine human gate.
- First-time external trust, billing/organization access, protected inputs, DNS ownership, registries, and bootstrap runner connectivity are prerequisites; after supplied, routine provisioning is pipeline-owned.
