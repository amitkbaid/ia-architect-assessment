# Multi-tenant GCP platform

This repository is an implementation reference for a 15-20 product, 200+ customer platform spanning GKE, Cloud Run, and Compute Engine managed instance groups. It uses environment projects, a central Shared VPC, production cells grouped into deployment rings, and independently versioned customer-product releases.

The repository is safe-by-default: examples are synthetic, untrusted PRs cannot obtain cloud identity, and no state, plan, credential, kubeconfig, customer data, or generated password belongs in source control. A protected merge-to-`main` workflow performs the authorized cloud rollout automatically.

## What is implemented

- Pinned Terraform modules and roots for organization folders, the platform and environment projects, Shared VPC/NAT, GKE Standard cells, and two-member PostgreSQL stateful MIGs.
- A Packer image factory with a build-time Ansible handoff and an exact immutable image-reference contract consumed by Terraform.
- Runtime Ansible for the exact stateful-disk contract, PostgreSQL replication, customer databases, pipeline-controlled replica-first MIG changes, stable writer DNS, target-bound failover, and fenced-node reseed.
- A protected bootstrap path and Argo CD desired state for the environment -> ring -> cell -> cluster -> customer -> product hierarchy, Karpenter application capacity, central namespaced Config Connector, public/private ExternalDNS, isolated runner pools, Cloud Run cohorts, and the internal mesh path.
- Purpose-scoped GitHub OIDC/WIF trust for each protected workflow/environment, immutable third-party Action pins, and a fail-closed two-phase edge bootstrap that derives the public address only from a Ready Config Connector resource.
- A shared Helm library and thin product chart with two synthetic customers pinned to different immutable versions and configuration.
- OPA policies for Terraform plan JSON with sanitized allow, deny, and unknown-value fixtures.
- A single automatic post-merge dependency graph for bootstrap, image build, exact-plan Terraform apply, GitOps reconciliation, environment-separated MIG/Ansible lifecycle, interface-bound customer onboarding/data refresh, and end-to-end cloud health verification.
- Three separate architecture diagrams and operational runbooks.

This is an implementation reference, not a deployed environment. Cloud-changing operations were not executed while building or validating the repository. The checked-in protected workflows are nevertheless complete deployment paths: Terraform plans run for internal pull requests and a merge to `main` re-plans, enforces OPA, and applies the exact accepted plan.

Repository evidence is deliberately classified: checked-in desired state is
not proof of cloud deployment; local static/synthetic checks are not an
authenticated plan; and backend-disabled Terraform validation is not a GCP
API test. See [Verification](docs/verification.md) for the exact evidence and
remaining cloud-only checks.

## Architecture at a glance

```text
GCP organization
├── Networking folder/project: one Shared VPC, environment subnets, Cloud NAT
├── Platform folder/project: state bucket, platform GKE, Argo CD, runners, controllers
├── Dev folder/project: on-demand lower-environment cells
├── Stage folder/project: on-demand lower-environment cells
├── UAT folder/project: two initial cells, expandable to four
└── Production folder/project
    ├── ring-01: cell-01, cell-02
    ├── ring-02: cell-03, cell-04
    ├── ring-03: cell-05, cell-06
    └── ring-04: cell-07, cell-08
```

Each production cell starts with one GKE cluster and a maximum of 25 customer
placements in the checked-in validation policy. A cell may reference
additional clusters later. Cloud Run frontends are cell/product services whose
immutable tagged revisions form customer cohorts. GKE backends use one Helm
release and exact Service name per customer-product. Each environment has an
independent PostgreSQL cluster in a regional stateful MIG; each customer gets a
separate database in that cluster.

See [Architecture](docs/architecture.md) for the full model and these runtime-specific diagrams:

- [GKE cell and ring architecture](docs/diagrams/gke-architecture.md)
- [Cloud Run frontend and routing architecture](docs/diagrams/cloud-run-architecture.md)
- [PostgreSQL stateful MIG architecture](docs/diagrams/postgresql-mig-architecture.md)

## Repository map

| Path | Purpose |
|---|---|
| `terraform/` | GCP foundation and runtime infrastructure |
| `packer/` | Immutable PostgreSQL GCE image build |
| `ansible/` | Image-build and runtime database automation |
| `gitops/` | Argo CD, cells/rings, Karpenter, KCC, and ExternalDNS desired state |
| `helm/` | Shared library and product backend chart |
| `policy/` | OPA policy for Terraform plan JSON |
| `automation/` | Reviewed onboarding and same-customer data-refresh requests plus masking SQL |
| `.github/workflows/` | Credential-free PR checks, trusted PR planning, and automatic post-merge rollout |
| `docs/operations/` | Onboarding, release, data refresh, database, and migration runbooks |
| `docs/diagrams/` | Three repo-renderable Mermaid diagrams |
| `docs/prompt-log.md` | AI prompt/delegation record required by the assignment |

## Start here

1. Read the [Deployment and Operations Guide](docs/deployment-guide.md) for the complete prerequisite, rollout, verification, and rollback sequence.
2. Read [Setup and local reproduction](docs/setup.md).
3. Run the credential-free checks described in [Verification](docs/verification.md).
4. Review [Customer 201 onboarding](docs/operations/customer-onboarding.md) and [release promotion and rollback](docs/operations/release-promotion.md).
5. Configure the documented initial WIF, runner, protected-storage, secret, and GitHub environment prerequisites. Post-merge environments must restrict deployments to `main` and have no required reviewers; after that one-time setup, approving and merging a PR starts every applicable rollout stage automatically.

For a controlled first installation, set `automation/rollout-phase` through
`bootstrap`, `organization`, `networking`, `platform-foundation`,
`infrastructure`, `gitops`, and finally `full` in separate reviewed PRs. The
classifier enforces that order. Each PR receives a real credentialed Terraform
plan and OPA evaluation for the selected root after its upstream state exists;
the first bootstrap plan is ephemeral until the state bucket is created.

## Scope boundaries

The design intentionally documents rather than implements automatic database HA, backups, request authentication, Cloud Armor, workload mTLS/authorization, sidecar injection, NetworkPolicy enforcement, and the production secret-sealing/external-secret lifecycle. See [Decisions and limitations](docs/decisions/architecture-decisions.md).

Publication is deliberately left for a later instruction.
