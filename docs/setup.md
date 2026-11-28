# Setup and local reproduction

## Safety and prerequisites

The local workflow renders and validates code only. Do not run `terraform apply`, `packer build`, cluster registration, image publication, DNS mutation, or an Ansible playbook against a real inventory from an unprotected workstation.

Useful local tools are:

- Terraform `>= 1.10, < 2.0`
- Packer `>= 1.14, < 2.0`
- Ansible Core and `ansible-lint`
- Helm 3
- OPA
- Kustomize
- Python 3 and Bash

Provider/module/plugin/collection installation requires internet access but no GCP identity. Authoritative planning and all cloud operations require protected short-lived credentials.

## Repository-wide checks

Use the checked-in orchestration command when available:

```bash
scripts/validate.sh
```

If a tool is unavailable, the script reports that local limitation; it must not turn a real validation failure into success. The component commands below can also be run directly.

Evidence terms used throughout this repository:

- **Static:** parsing, formatting, source/contract inspection, and safety scans.
- **Synthetic:** sanitized fixtures and documentation-only identities/CIDRs.
- **Backend-disabled:** Terraform provider/module initialization and validation without GCS state or GCP refresh.
- **Authenticated plan:** a protected read of state/GCP followed by plan JSON and OPA; not run here.
- **Cloud-backed:** build, bootstrap, registration, reconciliation, DNS/database mutation, or smoke test; not run here.

## Terraform

Format the full tree without credentials:

```bash
terraform fmt -check -recursive terraform examples/terraform
```

Initializing a root with its backend disabled downloads pinned modules/providers but does not read GCS state:

```bash
terraform -chdir=terraform/roots/environments/dev/cells/cell-01 init -backend=false
terraform -chdir=terraform/roots/environments/dev/cells/cell-01 validate
```

To reproduce the repository-wide backend-disabled pass used during
implementation:

```bash
CI_TERRAFORM_VALIDATE=1 scripts/ci/validate-terraform.sh
```

The root order is bootstrap, organization, Shared VPC, platform foundation/GKE, environment foundation, then that environment's database and cells. The merge workflow reads the matching small file under `examples/terraform/` directly from the reviewed commit. Keep those files non-secret; never copy state outputs or credentials into tfvars.

Bootstrap begins with local state inside the automatic `bootstrap` job. The job creates the platform/state foundation, migrates bootstrap state using the documented backend contract, and publishes its fixed output interface. A workstation does not run this migration. Every other GCS state prefix exactly mirrors its directory under `terraform/roots/`.

## Ansible

Install dependencies into a local path, then syntax-check against the synthetic inventory:

```bash
python3 -m pip install -r ansible/requirements.txt
ansible-galaxy collection install -r ansible/requirements.yml -p ansible/.collections
ANSIBLE_CONFIG=ansible/ansible.cfg \
  ansible-playbook -i ansible/inventories/synthetic/hosts.yml \
  ansible/playbooks/image-build.yml --syntax-check
ansible-lint ansible
```

The synthetic inventory contains documentation-only addresses. Do not remove `--syntax-check` to run modifying playbooks against it.
With the pinned `ansible-core==2.17.7` and `ansible-lint==24.10.0`, all eight
playbooks passed syntax checks and the production lint profile reported zero
failures and zero warnings across 44 files. These are native local checks, not
dynamic-inventory or database execution.

## Packer

Validate syntax without starting a GCE builder:

```bash
cd packer/postgresql
packer init .
packer fmt -check .
packer validate -syntax-only -var-file=example.pkrvars.hcl .
cd ../..
```

Test the manifest-to-Terraform handoff with the sanitized example:

```bash
packer/postgresql/scripts/read-image-reference.sh \
  packer/postgresql/examples/packer-manifest.example.json
```

The result must be an exact `projects/<project>/global/images/<name>` reference, never an image family.

The protected image build is the `packer` job in `.github/workflows/platform-rollout.yml` on the
ephemeral self-hosted labels `[self-hosted, linux, packer, vpc-connected]`.
The runner is the `runner-packer/packer-runner` KSA in platform GKE and reaches
the no-external-IP builder through the Terraform platform subnet
(`platform-shared-platform` in the synthetic example). Terraform grants the
Packer GSA subnet use, creates a source-CIDR/target-service-account TCP/22
firewall rule, and Cloud NAT provides package egress. Local `packer validate`
does not verify that GCP path.

## Helm

```bash
bash helm/verify.sh
```

This builds the pinned local library dependency, lints/schema-validates the product chart, renders customer201 and customer202, checks distinct immutable digests/configuration, and proves invalid mutable/unknown values are rejected.

Contract v2 also proves the release and Service name are exactly
`<customer>-<product>` and rejects an incorrect release name. Mesh routes
consume `<customer>-<product>.<customer>.svc.cluster.local`.

## OPA

```bash
opa test policy/guardrails.rego policy/guardrails_test.rego --verbose
policy/bin/evaluate.sh policy/fixtures/allow.json
! policy/bin/evaluate.sh policy/fixtures/deny.json
! policy/bin/evaluate.sh policy/fixtures/unknown.json
```

The deny and unknown fixtures must return non-zero. Real Terraform plan JSON must never be committed or uploaded to public CI artifacts.

## GitOps

```bash
gitops/verify.sh
kustomize build gitops/environments
kustomize build gitops/platform
kustomize build gitops/platform/runners
kustomize build gitops/catalog/workload/karpenter
```

`gitops/verify.sh` runs positive checks plus negative fixtures for duplicate
customer placement, an invalid cluster tuple, more than 25 customers in a
cell, and duplicate host cohorts. It cross-renders Helm v2 Services and mesh
destinations, compares the Terraform bootstrap taint with the Karpenter
toleration, validates exact runner labels and the
`external-dns/external-dns` KSA, and proves synthetic interface fixtures are
absent from live Kustomizations. Pipeline validation also renders central
Config Connector contexts for every cell and `kcc-edge-{dev,stage,uat,prod}`
from Terraform outputs, then proves an ambiguous environment identity is
rejected.

These commands render desired state only. CRD admission, Argo ApplicationSet
expansion against registered clusters, central Config Connector context
reconciliation, ExternalDNS changes, internal load-balancer allocation, and
Karpenter node creation require authenticated clusters/GCP and are not local
checks.

## Authenticated plan gate

The protected pipeline uses short-lived GCP credentials and separates plan permissions from apply permissions:

```text
PR:   validate -> terraform plan -out=tfplan -> terraform show -json -> OPA
main: validate -> fresh plan -out=tfplan -> show -json -> OPA -> exact-plan apply
```

OPA itself does not need GCP credentials. Terraform needs controlled access to GCS state and read access to GCP for the PR plan. The protected `terraform-apply` identity receives the separately scoped mutation permissions. PR plans are review evidence; the merge workflow always creates and applies a fresh plan from the merged revision and current state.

See [Verification](verification.md) for the exact local/GCP boundary.

The automatic protected workflows are `.github/workflows/authenticated-plan.yml`
for trusted internal pull requests and `.github/workflows/platform-rollout.yml`
for a push to `main`. The latter classifies the merged diff and starts every
applicable bootstrap, Packer, Terraform, GitOps, MIG/Ansible, onboarding,
data-refresh, and verification job. There is no `workflow_dispatch` or normal
workstation deployment path. Its entrypoints live under `scripts/pipeline/`
and require configured OIDC/WIF, reviewed non-secret inputs, protected
storage/secrets, and runner pools. Post-merge
GitHub environments restrict branches to `main` but have no required reviewers;
the PR is the human approval gate. `.github/workflows/pr-validation.yml` is the
credential-free path and invokes `scripts/validate.sh` with strict tool checks.

The platform Terraform output contains six purpose-scoped WIF subjects:
`terraform-plan`, `terraform-apply`, `packer-image-build`, `platform-bootstrap`,
`ansible-nonproduction`, and `ansible-production`. Each combines its expected
`workflow_ref`, protected environment, allowed ref, and exact subject
principal; the plan identity is limited to internal PR merge refs targeting
`main`, while every mutation identity is pinned to `refs/heads/main`. The local
pipeline validator rejects wrong workflow/ref/environment combinations,
cross-purpose impersonation, repository-wide `principalSet` membership, and a
`job_workflow_ref`-only claim. The exact output object is `{identity,
environment, workflow_ref, ref, subject, principal}`.
All external GitHub Actions are pinned to full 40-character commit SHAs with a
human-readable release comment.

Set repository variable `GCP_PLATFORM_BOOTSTRAPPED=false` before the first
merge. The external bootstrap WIF must authorize two exact bootstrap-boundary
tuples with separate service accounts: a trusted same-repository
`authenticated-plan.yml` PR targeting `main` uses a read-only GSA through
`terraform-bootstrap-plan`; `platform-rollout.yml` on `main` uses the mutation
GSA through `terraform-bootstrap`. The trusted first PR creates a real bootstrap plan and evaluates its
exact JSON with OPA; it is ephemeral because the evidence bucket does not yet
exist. Staged `organization`, `networking`, and `platform-foundation` PRs then
plan exactly one root each, after the preceding merge has created its required
remote state. The successful `platform-foundation` job publishes purpose
identities and changes the variable to `true`.

For sequential first installation, change `automation/rollout-phase` in one
reviewed PR at a time: `bootstrap`, `organization`, `networking`,
`platform-foundation`, `infrastructure`, `gitops`, then `full`. The classifier
rejects skipped or reversed transitions and implementation paths outside the
selected phase. Platform GitOps is deliberately held until all protected
Terraform interfaces exist. `full` is the permanent steady-state setting.

The protected bootstrap consumes complete non-secret `terraform output -json`
documents for platform foundation, platform GKE, and every cell. It renders
labels/annotations, merges them into bootstrap-owned Argo cluster Secrets,
installs one Config Connector operator on platform GKE, creates namespaced
contexts there for cell KCC identities and for each environment's edge
application, registers workload clusters, and seeds the root Application. Edge
contexts are accepted only when all cell outputs for that environment resolve
to one project and one Config Connector GSA. Checked-in ConfigMap-shaped
interface records and values are fixtures only; the bootstrap does not apply
them. Workload clusters never install Config Connector.

The protected database-runtime matrix sends dev, stage, and UAT only to the
`ansible-nonproduction` environment/runner and prod only to
`ansible-production`. It accepts only the bounded operations
`post-mig-change`, `failover`, `endpoint-update`, `reseed`, and
`customer-onboard`. Customer onboarding validates identifiers, accepts no
managed-instance input, requires `ONBOARD:<cluster>:<customer>`, and receives
the database password only from Secret Manager at runtime. Local checks test
its allow and deny paths; cloud execution remains unverified in this repository.

## GitOps deployment prerequisites

Terraform creates both the authoritative public product zone and the
Shared-VPC-visible private internal zone. Public ExternalDNS runs on platform
GKE; private service-source ExternalDNS runs in each workload cluster. Both
use KSA `external-dns/external-dns` and the exact Terraform-published GSA and
zone identifiers.

The production edge desired state deliberately references a pre-existing GCP
Certificate Manager map named `prod-products-managed`. Before authenticated
sync, that map must contain GCP-managed wildcard certificates validated
through Cloud DNS. No certificate key material is stored here.

The reviewed `gitops/interface-values/edge-input.example.json` file has one
field only:

```json
{"certificate_map_ref":"projects/REAL_PROJECT/locations/global/certificateMaps/prod-products-managed"}
```

The operator must not supply an IP address. In phase one, bootstrap validates
the map reference and merges `edge-address-ready=false` onto the deterministic
production edge-owner Argo cluster Secret; only the infrastructure Application
can then reconcile. Bootstrap waits for
`ComputeAddress/prod-products.status.address`, validates the returned public
IPv4 address, and merges phase-two metadata with
`edge-address-ready=true`. Only that label selects the separate DNS
Application. Documentation, private, shared, loopback, link-local, multicast,
and reserved ranges are rejected. This lifecycle is locally tested but was not
executed against a cluster or GCP.

The combined Cloud Run v3/v4 example is steady state. It assumes retained
revision `prod-r01-c01-product-a-v3-a1b1` already exists. A real promotion is
two-stage: reconcile the new immutable revision/tag first, then change host
cohorts while retaining the old tag for rollback.

Cloud Run's rendered base URL uses the private gateway FQDN from the live Argo
cluster-Secret annotations. Workload ExternalDNS maps that FQDN to the
`cell-gateway` internal LoadBalancer, and Istio routes the retained customer
host plus `/product-a/api` to the Helm v2 Service. This path is locally
cross-rendered but remains cloud-unverified.
