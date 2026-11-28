# GitHub workflow contract

PR review and merge to `main` are the final human actions in the normal
rollout. The repository has three workflows:

| Workflow | Trigger | Purpose |
|---|---|---|
| `pr-validation.yml` | Every relevant pull request | Credential-free formatting, static, synthetic, render, policy, and safety checks. Forks receive no GCP identity. |
| `authenticated-plan.yml` | Same-repository pull request to `main` | Uses purpose-scoped WIF to plan affected Terraform roots against current state and evaluate the exact plan JSON with OPA. Evidence stays in private GCS and is never applied. |
| `platform-rollout.yml` | Push to `main` | Classifies the merged diff and automatically runs every applicable provisioning, deployment, runtime, and verification stage. |

## Automatic post-merge dependency graph

```text
classify
  |-- bootstrap --> prerequisite foundation --|
  |                    +--> packer -- image --+--> terraform
  |                                           |      |
  |-------------------------------------------|      +--> database-runtime
  |                                                          |
  |                                                   platform-gitops
  |                                                          |
  +----------------------------------------------------> data-refresh
                                                             |
  platform-gitops + database-runtime + data-refresh ------> verify
                                                             |
                                                         rollout-gate
```

- `bootstrap` creates the protected state and automation foundation and
  migrates bootstrap state. It uses the externally established bootstrap WIF
  trust, then publishes fixed non-secret output interfaces to protected GCS.
- `foundation` is the workflow job used by the `organization`, `networking`,
  and `platform-foundation` phases. In staged mode it applies exactly one root
  per merge. Only `platform-foundation` publishes purpose-scoped WIF identities
  and sets their repository variables for subsequent workflow runs.
- `packer` runs only for image-factory changes. It invokes
  `ansible/playbooks/image-build.yml`, publishes an immutable GCE image, and
  exposes the exact image self-link as a job output.
- `terraform` generates a new merged-commit plan for every dependency-ordered
  affected root, evaluates the exact plan JSON with OPA, and applies that exact
  binary plan. An image build forces all four database roots into the run and
  injects the immutable self-link. State-specific operations are globally
  serialized by workflow concurrency. Plans, JSON, tfvars, state, and outputs
  are kept in protected storage rather than GitHub artifacts.
- `platform-gitops` assembles the fixed Terraform output interfaces, installs
  or reconciles Argo CD and Config Connector, registers all cell clusters, and
  seeds the merged commit SHA as the root desired revision.
- `database-runtime` is a four-target matrix. Dev/stage/UAT use
  `ansible-nonproduction`; prod uses `ansible-production`. Each target verifies
  the MIG image, performs replica-first bounded Ansible operations, and runs
  only onboarding requests for that environment.
- `data-refresh` executes only added/modified, strict production-to-UAT
  requests. It binds targets to protected Terraform/GitOps interfaces, uses
  separate central-Argo and UAT kubeconfigs, pauses every product application
  that shares the customer database, and content-binds its completion marker.
- `verify` waits for Argo applications, GKE Deployments and pods, Config
  Connector Cloud Run resources, exact Cloud Run revision traffic, and the
  merged root revision, then sends an HTTPS customer-host request through the
  host-derived product frontend-to-backend health path. MIG verification occurs in
  `database-runtime`.
- `rollout-gate` fails unless every applicable upstream job succeeded or was
  deliberately skipped by classification.

Every state-changing GitHub environment must restrict deployment branches to
`main` and must have **no required reviewers**. PR branch protection supplies
the human review gate; an environment reviewer after merge would violate the
automatic-rollout contract. WIF conditions bind the exact workflow ref,
environment subject, repository, and main ref.

Before `GCP_PLATFORM_BOOTSTRAPPED=true`, a trusted internal PR uses the
externally established read-only bootstrap-plan identity; only the main-branch
bootstrap job receives the mutation identity. A `bootstrap`/first `full` PR
creates an ephemeral credentialed bootstrap plan and evaluates its exact JSON
with OPA. Staged `organization`, `networking`, and `platform-foundation` PRs
each plan one root after the preceding merge creates its upstream state. The
successful `platform-foundation` job sets the variable and publishes
steady-state identities. Deleted operation-request files are immutable records,
not reverse operations.

`automation/rollout-phase` controls initial rollout sequencing:

```text
bootstrap -> organization -> networking -> platform-foundation -> infrastructure -> gitops -> full
```

Staged phases fail on a skip, regression, or files outside that phase. `full` is the
steady-state mode and retains affected-root deployment. Platform GitOps is
held until the `gitops` phase so it cannot consume interfaces that have not
yet been produced.

## Protected configuration

Repository/environment administrators provide the variables named in
`docs/deployment-guide.md`: initial bootstrap WIF, private GCS
evidence/interface prefixes, the GitOps repository URL, and the immutable
masking image. Routine non-secret Terraform/Packer/edge inputs are reviewed in
Git. Secrets contain the GitHub variable-administration token and PostgreSQL
replication material. No service-account key is supported.

The platform, Packer, and Ansible jobs require ephemeral self-hosted runners
with their declared labels and private network reachability. An externally
supplied first runner set is a bootstrap prerequisite; the Terraform/GitOps
runner pools take over normal operation after platform reconciliation.
