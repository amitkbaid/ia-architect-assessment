# Deployment and Operations Guide

This guide is for a DevOps engineer opening the repository for the first
time. PR review and merge to `main` are the last human actions in the normal
rollout. Do not run Terraform, Packer, Argo CD, or runtime Ansible manually.
The protected workflow performs applicable provisioning, deployment, and
verification after merge.

Commands marked **Local - verified** were exercised without GCP credentials.
Steps marked **GCP - unverified** are implemented but require the external
prerequisites and a real environment; no cloud mutation was run while this
repository was prepared.

## 1. Start here

### What the platform deploys

- A networking host project owns one Shared VPC, non-overlapping environment
  subnets, GKE secondary ranges, Cloud NAT, and public/private Cloud DNS zones.
- A platform project owns the GCS Terraform state bucket, platform GKE,
  Argo CD, central Config Connector, ExternalDNS, and isolated runner pools.
- Dev, stage, UAT, and prod each use an environment service project rather
  than one project per customer.
- A cell is the blast-radius boundary. It contains one or more GKE clusters
  and cell/product Cloud Run frontends. The initial topology has one dev cell,
  one stage cell, two UAT cells, and eight prod cells.
- Two prod cells form one promotion ring. Policy limits a prod cell to 25
  customer placements.
- A customer has one namespace and one Helm release per customer-product.
  Cloud Run uses immutable revision cohorts. Each environment has one
  two-member PostgreSQL MIG with a separate database per customer.

The GitOps hierarchy is:

```text
root -> environment -> ring -> cell -> cluster -> customer -> product
```

The concrete example places `customer201` and `customer202` in prod ring 1,
cell 1. They run Product A with distinct immutable backend versions and
configuration.

### Repository map

| Path | Purpose |
|---|---|
| `examples/terraform/` | Reviewed, non-secret deployment choices consumed directly by CI |
| `terraform/` | Organization, project, network, GKE, identity, and PostgreSQL MIG roots/modules |
| `packer/` | Immutable PostgreSQL GCE image definition |
| `ansible/` | Image-build roles and post-boot PostgreSQL lifecycle |
| `gitops/` | Argo hierarchy, Karpenter, Config Connector, Cloud Run, edge, mesh, DNS, and runners |
| `helm/` | Shared library and Product A backend chart |
| `automation/` | Reviewed onboarding and prod-to-UAT refresh requests |
| `policy/` | OPA plan policy and allow/deny/unknown fixtures |
| `.github/workflows/` | PR checks, trusted PR plan, and automatic post-merge rollout |
| `scripts/pipeline/` | Fail-closed workflow entrypoints and interface handoffs |

Architecture diagrams:

- [GKE cell and ring architecture](diagrams/gke-architecture.md)
- [Cloud Run and external routing architecture](diagrams/cloud-run-architecture.md)
- [PostgreSQL stateful MIG architecture](diagrams/postgresql-mig-architecture.md)

### Automatic rollout order

1. PR validation runs credential-free checks. A trusted internal PR also runs
   an authenticated Terraform plan and OPA evaluation.
2. Merge triggers `.github/workflows/platform-rollout.yml`; global
   concurrency serializes state-changing main runs.
3. Bootstrap creates the platform project and state bucket, then migrates its
   own state to GCS.
4. The external bootstrap identity applies organization, Shared VPC, and
   platform identity foundations. It publishes steady-state GitHub variables
   automatically.
5. Packer builds an immutable image when image content changes.
6. Terraform re-plans the merged commit, evaluates the exact plan JSON with
   OPA, stores private evidence, and applies that exact binary plan.
7. Database automation performs replica-first MIG reconciliation and bounded
   Ansible operations. Git-declared onboarding requests run here.
8. After database prerequisites succeed, the GitOps job assembles Terraform
   output interfaces, reconciles platform controllers, registers cell
   clusters, and seeds the merged commit SHA.
9. Approved data-refresh requests run after GitOps and database prerequisites.
10. The verification job waits for Argo, GKE, Cloud Run, intended traffic,
    and an HTTPS request through the public host, Cloud Run frontend, and GKE
    backend health path; the final gate fails if any stage failed.

## 2. Prerequisites

### Local validation

| Tool | Version or constraint |
|---|---|
| Terraform | `>= 1.10, < 2.0`; CI uses `1.13.5` |
| Helm | CI uses `3.17.0` |
| OPA | CI uses `1.9.0` |
| Packer | `>= 1.14, < 2.0`; CI uses `1.14.2` |
| Kustomize | CI uses `5.6.0` |
| Ansible | `ansible-core==2.17.7`, `ansible-lint==24.10.0` |
| Other | Python 3, Ruby, Bash, `jq`, Git |

**Working directory:** repository root

**Replace:** `/path/to/ia`

**Local - verified:**

```bash
cd /path/to/ia
python3 -m pip install -r ansible/requirements.txt
ansible-galaxy collection install \
  -r ansible/requirements.yml -p ansible/.collections
CI_TERRAFORM_VALIDATE=1 scripts/validate.sh
```

Expected result: local/static/synthetic checks pass. Backend-disabled
Terraform validation is not an authenticated plan and does not prove GCP
behavior.

### Minimum external access

These are the only unavoidable first-time inputs. They establish authority;
the pipeline takes over routine provisioning after they exist.

| Supplied by | External prerequisite | Automated job that takes over |
|---|---|---|
| Organization/billing administrator | Organization and billing account plus a bootstrap GSA allowed to create folders/projects, attach billing, manage IAM, and create storage/network resources | `bootstrap` plus the three prerequisite foundation phases |
| Identity administrator | Bootstrap OIDC trust with separate bindings: a read-only bootstrap-plan GSA for trusted `authenticated-plan.yml` PRs in `terraform-bootstrap-plan`, and a mutation bootstrap GSA for `platform-rollout.yml` on `main` in `terraform-bootstrap` | `platform-foundation` creates all steady-state purpose identities |
| GitHub administrator | Protected `main`, required PR review/checks, workflow variables, environments, and a fine-scoped `GH_PLATFORM_ADMIN_TOKEN` able to set Actions variables | `platform-foundation` publishes provider and service-account variables |
| Runner administrator | Initial ephemeral runners with private routing for `[packer,vpc-connected]`, `[terraform,bootstrap]`, `[ansible,nonproduction]`, and `[ansible,production]` labels | GitOps reconciles the platform runner pools after platform GKE exists |
| DNS/security administrator | Controlled public domain and a validated GCP Certificate Manager map | Config Connector and ExternalDNS reconcile address/routing/DNS |
| Registry/security administrator | Immutable application images, GitHub App material for ARC, customer DB passwords in Secret Manager, replication secret, and a digest-pinned PostgreSQL masking image | Argo, Packer, Ansible, onboarding, and data-refresh jobs consume references only |

No service-account key is supported. The bootstrap-plan identity is read-only.
The separate main-only bootstrap mutation identity is necessarily broader
because it creates the purpose-scoped identities; normal later runs use the
published plan/apply/Packer/bootstrap/Ansible identities.

### GitHub environments and variables

Create these environments:

```text
terraform-bootstrap
terraform-bootstrap-plan
terraform-plan
terraform-apply
packer-image-build
platform-bootstrap
ansible-nonproduction
ansible-production
```

`terraform-bootstrap-plan` allows only trusted same-repository PR merge refs
targeting `main`; `terraform-bootstrap` and the other post-merge environments
allow only `main`. They have **no post-merge required reviewers**: branch
protection and PR approval are the human gate. The bootstrap-plan GSA is
read-only and cannot apply infrastructure.

Configure these repository/environment variables before the first merge:

| Variable | Meaning |
|---|---|
| `GCP_BOOTSTRAP_WORKLOAD_IDENTITY_PROVIDER` | Externally established bootstrap WIF provider |
| `GCP_BOOTSTRAP_PLAN_SERVICE_ACCOUNT` | Externally established read-only bootstrap and prerequisite-root planning GSA |
| `GCP_BOOTSTRAP_SERVICE_ACCOUNT` | Externally established bootstrap GSA |
| `GCP_TERRAFORM_STATE_BUCKET` | Name declared in `examples/terraform/bootstrap/terraform.tfvars.example` |
| `GCP_PROTECTED_PLAN_URI` | Prefix in that future bucket, for example `gs://BUCKET/evidence` |
| `GCP_TERRAFORM_INTERFACES_URI` | Prefix in that future bucket, for example `gs://BUCKET/interfaces` |
| `GCP_PROTECTED_PACKER_MANIFEST_URI` | Private manifest prefix, for example `gs://BUCKET/packer` |
| `GITOPS_REPOSITORY_URL` | Repository URL used by Argo CD |
| `MASKING_POSTGRES_IMAGE` | Immutable `registry/image@sha256:...` used for masking |

The `foundation` workflow job, during the `platform-foundation` phase,
automatically sets:

```text
GCP_WORKLOAD_IDENTITY_PROVIDER
GCP_TERRAFORM_PLAN_SERVICE_ACCOUNT
GCP_TERRAFORM_APPLY_SERVICE_ACCOUNT
GCP_PACKER_SERVICE_ACCOUNT
GCP_PLATFORM_BOOTSTRAP_SERVICE_ACCOUNT
GCP_ANSIBLE_SERVICE_ACCOUNT
GCP_PLATFORM_BOOTSTRAPPED
```

Set `GCP_PLATFORM_BOOTSTRAPPED=false` initially. A trusted first PR uses the
external read-only bootstrap-plan identity to create a real Terraform plan and evaluate its
exact JSON with OPA. The successful `platform-foundation` phase publishes
steady-state identities and changes the variable to `true`.

Required secrets are `GH_PLATFORM_ADMIN_TOKEN`,
`POSTGRES_REPLICATION_PASSWORD`, and any controller credential material
documented by the GitOps manifests. Customer passwords remain in GCP Secret
Manager. Non-secret Terraform and Packer choices are reviewed in Git; there
is no protected-object upload between PR approval and rollout.

### Reviewed configuration

Replace documentation-safe values in:

```text
examples/terraform/bootstrap/terraform.tfvars.example
examples/terraform/organization/terraform.tfvars.example
examples/terraform/networking/shared-vpc/terraform.tfvars.example
examples/terraform/platform/foundation/terraform.tfvars.example
examples/terraform/platform/gke/terraform.tfvars.example
examples/terraform/environments/<env>/**/terraform.tfvars.example
packer/postgresql/example.pkrvars.hcl
gitops/interface-values/edge-input.example.json
```

These files must contain only non-secret deployment choices. The Packer job
overrides `source_commit`, `build_id`, and `content_version` from the merged
SHA and GitHub run, so every retry gets a unique immutable image name.

### Before submitting the first PR

Complete this checklist in order:

1. Confirm the organization ID, billing account, approved regions, domain,
   CIDRs, and repository name.
2. Create the bootstrap GSA and grant only the organization, billing, project,
   storage, IAM, and network permissions required by bootstrap/foundation.
3. Configure bootstrap WIF for two exact, purpose-separated entry points:
   trusted internal `authenticated-plan.yml` PRs targeting `main` impersonate
   only the read-only plan GSA through `terraform-bootstrap-plan`; only
   `platform-rollout.yml` on `main` may impersonate the mutation bootstrap GSA
   through `terraform-bootstrap`.
4. Protect `main`, require PR approval/checks, create the eight GitHub
   environments, variables, and secrets listed above, and set
   `GCP_PLATFORM_BOOTSTRAPPED=false`.
5. Provide the four initial runner label sets and verify their private routing,
   Cloud NAT, registry access, and SSH path where applicable.
6. Create or validate the public domain, Certificate Manager map, immutable
   application images, masking image, and required Secret Manager entries.
7. Replace every documentation-safe value in the reviewed configuration. Do
   not put credentials, customer data, Terraform state, or plan files in Git.
8. Choose the rollout style in `automation/rollout-phase`: use `full` for one
   dependency-gated rollout, or begin with `bootstrap` for phased rollout.
9. Run the local command above and resolve every failure before opening the
   PR. Local validation complements, but does not replace, the credentialed
   PR plan.

<!-- pagebreak -->

## 3. End-to-end rollout

### Step 1 - Open the infrastructure PR

#### Input and file map

The files below have an `.example` suffix, but in this repository they are the
actual reviewed pipeline inputs. **Edit these exact files in place. Do not
create another tfvars file elsewhere; the workflow will not read it.** Keep
the files non-secret. Replace their synthetic values with your real project,
network, region, and repository choices.

| What this sets up | Edit this exact file | Example already in the file |
|---|---|---|
| Choose how the first installation runs: one complete run or small controlled stages | `automation/rollout-phase` | `bootstrap` starts the staged sequence; `full` is normal steady-state operation |
| Create the platform project and Terraform state bucket | `examples/terraform/bootstrap/terraform.tfvars.example` | `platform_project_id = "acme-platform-example"` |
| Create the organization folder/project structure | `examples/terraform/organization/terraform.tfvars.example` | `organization_id = "123456789012"` |
| Create the Shared VPC, environment subnets, NAT, and DNS zones | `examples/terraform/networking/shared-vpc/terraform.tfvars.example` | `region = "asia-south1"`, subnet `10.10.0.0/20` |
| Create the GitHub-to-GCP platform identities | `examples/terraform/platform/foundation/terraform.tfvars.example` | `github_repository = "acme/platform"` |
| Create the platform GKE cluster | `examples/terraform/platform/gke/terraform.tfvars.example` | Master range `172.16.0.0/28`; replace `203.0.113.10/32` with approved egress |
| Create each dev, stage, UAT, and prod project | `examples/terraform/environments/<env>/foundation/terraform.tfvars.example` | Follow the dev file, then update the project ID in each environment |
| Create the two-node PostgreSQL MIG in each environment | `examples/terraform/environments/<env>/database/terraform.tfvars.example` | Dev uses `n2-standard-4` in two zones; Packer supplies the image during image rollout |
| Create each cell's GKE cluster | `examples/terraform/environments/<env>/cells/<cell>/terraform.tfvars.example` | Follow dev `cell-01`; give every cluster a unique master `/28` |
| Build the PostgreSQL VM image | `packer/postgresql/example.pkrvars.hcl` | Debian 12 source image; the pipeline supplies commit/build versions |
| Connect the external load balancer to the managed certificate map | `gitops/interface-values/edge-input.example.json` | `projects/acme-prod-example/locations/global/certificateMaps/prod-products-managed` |

Do not invent a second input file for secrets. GitHub configuration belongs
in **Settings -> Environments** and **Settings -> Secrets and variables ->
Actions**, using the names in the prerequisites section. Database passwords
and other runtime secrets belong in Secret Manager; Git contains only their
names.

After editing the files, run `scripts/validate.sh`, fix any errors, and open a
PR to `main`. Do not commit secrets, state, plans, kubeconfigs, passwords, or
customer data.

PR jobs:

```text
pr-validation:       fmt/lint/render/static/synthetic checks, no credentials
authenticated-plan:  current state -> binary plan -> exact JSON -> OPA
```

#### What happens when the PR is opened

| PR change | Check that runs | What you should see |
|---|---|---|
| Any PR | `Public credential-free validation / validate` | A green check ending with `All available repository validation checks passed.` |
| First trusted Terraform PR | `first-bootstrap-plan-and-policy` | OPA accepts the real bootstrap plan. The temporary plan is deleted because the protected bucket does not exist yet. |
| Later trusted Terraform PR | `plan-and-policy` | OPA accepts each affected plan. Private plan files and checksums are stored below `GCP_PROTECTED_PLAN_URI/pr-<PR number>/...`; no public artifact is created. |
| GitOps-only PR | Credential-free validation | Helm, Kustomize, placement, and cohort checks are green. No Terraform plan is expected. |
| Invalid change | The relevant check fails | The PR cannot merge. The first failed step explains the problem, and nothing is deployed. |

A PR validates and plans; it does not deploy. Fork PRs never receive GCP
credentials. After merge, the workflow creates a new plan from `main` before
applying anything.

### Step 2 - Merge once checks and review pass

There is no command to run after merge. Watch **Automatic platform rollout
after merge** in GitHub Actions. For each affected Terraform root it performs:

```text
init against GCS state
-> validate
-> plan -out
-> show the exact plan as JSON
-> OPA evaluation
-> private evidence upload
-> apply that exact binary plan
-> fixed private output-interface upload
```

If a plan, policy, apply, or health check fails, later jobs stop and
`rollout-gate` turns red.

### Optional phased first rollout

The setup supports sequential rollout through the reviewed
`automation/rollout-phase` file. Use one PR and merge for each row:

| Phase | What it creates | Files to edit |
|---|---|---|
| `bootstrap` | Platform project and Terraform state bucket | `automation/rollout-phase` and bootstrap tfvars example |
| `organization` | Organization folders and project placement | Phase file and organization tfvars example |
| `networking` | Shared VPC, subnets, NAT, and DNS | Phase file and Shared VPC tfvars example |
| `platform-foundation` | Steady GitHub-to-GCP identities | Phase file and platform-foundation tfvars example |
| `infrastructure` | Platform/environment GKE clusters, PostgreSQL MIGs, and image | Phase file, platform GKE, environment, cell, and Packer inputs |
| `gitops` | Argo controllers and GKE/Cloud Run application desired state | Phase file plus `gitops/` and `helm/` desired state |
| `full` | Normal ongoing operation | Set only `automation/rollout-phase` to `full` |

Use one PR and merge per row. The workflow rejects skipped or reversed phases.
Leave the file at `full` after installation.

### Step 3 - GKE and Helm

Configure customer-product desired state under:

```text
gitops/environments/<environment>/rings/<ring>/cells/<cell>/clusters/
  <cluster-id>/customers/<customer>/products/<product>.yaml
```

Set an immutable image digest and the required chart/configuration versions.
After merge, Argo creates or updates the namespace and Helm release. The run is
successful when Argo is Healthy/Synced and the Deployment has ready pods.

### Step 4 - Cloud Run and edge

Cloud Run is managed by GitOps. One service serves a cell/product, and customer
hostnames select a retained revision cohort.

```text
customer host -> external Application Load Balancer -> host cohort backend
-> serverless NEG -> tagged Cloud Run revision -> Direct VPC egress
-> cell internal gateway -> mesh host/path route -> customer GKE Service
```

Use two reviewed merges for a new cohort:

1. Add the immutable revision/tag and merge. Automatic verification waits for
   Config Connector and the Cloud Run service.
2. Move the selected hostnames to that cohort and merge. Automatic
   verification compares desired revision/tag/percent with live traffic.

Keep the old tag for rollback. The PR fails if a hostname appears in two
cohorts.

### Step 5 - Packer, Ansible, and PostgreSQL MIG

Changing Packer or image-build Ansible content automatically starts this chain:

```text
merged SHA/run -> private Packer builder -> image-build.yml
-> immutable image + protected manifest -> exact image_self_link
-> TF_VAR_postgres_image_self_link -> database plans/templates/MIGs
-> role discovery -> replica recreate/configure -> controlled promotion
-> former-primary recreate/reseed -> template/topology verification
```

Packer builds the image; Terraform places its exact reference in the instance
template; Ansible configures the two database nodes after boot. The pipeline
updates the replica first and verifies both nodes. This is a controlled
rollout, not automatic database failover.

### Step 6 - Environment progression

The workflow is identical; only configuration, scale, and data rules differ.

| Environment | Initial cells | Release use | Data rule |
|---|---:|---|---|
| Dev | 1 | First integration; placement on demand | Synthetic/independent |
| Stage | 1 | Same immutable artifact after dev | Synthetic/independent |
| UAT | 2 | Business validation | Approved same-customer masked prod refresh |
| Prod | 8 in 4 rings | Ring 1 through ring 4; 25 customers/cell | Authoritative data |

Promotion changes only reviewed Git values. Do not rebuild an application
artifact during promotion.

## 4. Common operations

### Onboard a customer

Use these reviewed inputs together in one PR:

| Input | File to add or modify | Checked-in sample |
|---|---|---|
| Customer namespace, quota, and placement | `gitops/environments/<env>/rings/<ring>/cells/<cell>/clusters/<cluster>/customers/<customer>/` | Copy the `customer201/` structure under `gitops/environments/prod/rings/ring-01/cells/cell-01/clusters/prod-r01-c01-gke-01/customers/` |
| Customer-product version/configuration selection | `<customer>/products/<product>.yaml` and its referenced Helm values file | `customer201/products/product-a.yaml` and `helm/examples/product-a/customer201-product-a.yaml` |
| Public hostname cohort, if required | `gitops/environments/prod/edge/url-map.yaml` | `customer201.product-a.example.com` in the `v3` host rule |
| Database/owner/schema request | `automation/requests/onboarding/<request-id>.yaml` | Copy `automation/requests/onboarding/customer201.example.yaml`; remove `.example` in the executable filename and use a new request ID |

Add the four inputs, then open a PR. After merge, Argo deploys the product and
the database job creates the customer database, owner, and schemas. Terraform
runs only if the PR also adds capacity.

### Add a product

| Input | File to add or modify | Checked-in sample |
|---|---|---|
| Product chart and schema | `helm/charts/<product>/` | `helm/charts/product-backend/` |
| Product/environment/ring/cell/customer values | `helm/examples/<product>/` or the equivalent product catalog paths | `helm/examples/product-a/product.yaml`, `environment-prod.yaml`, `ring-01.yaml`, `cell-01.yaml`, and customer files |
| Customer product declaration | `<customer>/products/<product>.yaml` | The checked-in customer201 Product A declaration |
| GKE mesh route | Target cluster `runtime/mesh/` | `runtime/mesh/customer201-route.yaml` in the production example cluster |
| Cloud Run service, revision, and cohort | Target cell `kcc/` | `cloud-run-product-a.yaml`, `cohort-v3.yaml`, and `cohort-v4.yaml` in prod ring 1/cell 1 |
| External hostname routing | `gitops/environments/prod/edge/url-map.yaml` | Product A host rules and path matchers |

Add the listed files and merge first in dev. Promote the same immutable images
through stage, UAT, and production rings. Shared chart, routing, schema, or
capacity changes need broader review because they may affect many customers.

### Promote or roll back one customer

| Runtime | Reviewed input location | Example change |
|---|---|---|
| GKE backend | Customer product declaration and referenced Helm customer values | Change the immutable `image.digest`, `release.version`, or `configuration.version` in `helm/examples/product-a/customer201-product-a.yaml`; restore the previous values to roll back |
| Cloud Run frontend | Cell `kcc/cloud-run-<product>.yaml`, cohort files, then `gitops/environments/prod/edge/url-map.yaml` | Create/retain a tagged revision first; in a separate PR move only the customer hostname between the checked-in `v3` and `v4` host rules |
| Database schema compatibility | Product migration hook/values | Follow the enabled Product A migration example; use expand/contract and do not encode a destructive rollback |

Make the change in Git and merge it. Rollback is another PR that restores the
previous digest or hostname cohort. Do not use console traffic changes, and do
not assume a destructive database migration can be rolled back safely.

### Approved same-customer data sharing

Only prod-to-UAT for the same customer is allowed.

| Input | File to add or modify | Checked-in sample |
|---|---|---|
| Masking SQL | `automation/masking/<customer>.sql` | `automation/masking/customer201.sql` |
| Masking assertion | `automation/masking/<customer>-assert.sql` | `automation/masking/customer201-assert.sql` |
| Immutable refresh request | `automation/requests/data-refresh/<request-id>.yaml` | Copy `automation/requests/data-refresh/customer201.example.yaml`; use a new request ID and customer-scoped protected GCS URI |

Add the three inputs and open a PR. After merge, the job exports only that
customer, masks and verifies the data, restores it to UAT, and waits for every
affected application to recover. A failure stops the rollout. A completed
request is not repeated on retry.

Operation requests are immutable execution records. Deleting one does not
reverse onboarding or a refresh and is ignored by the execution loop. Use a
new reviewed desired-state change or recovery request for rollback.

### Runtime verification and rollback

| Runtime | Automatic verification | Git rollback |
|---|---|---|
| GKE/Helm | Argo Sync/Healthy, Deployment Available, ready containers, merged root SHA | Restore one customer-product's retained digest/config |
| Cloud Run | KCC Ready, desired revision/tag/percent equals live traffic, and each host succeeds on its derived `/<product>/api/health` path through Cloud Run to GKE | Return host to retained revision cohort |
| PostgreSQL MIG | Exact template image, two members, no active action, bounded Ansible topology sequence | Submit compatible prior image/config; pipeline still performs replica-first replacement |
| Data refresh | Mask assertion, restore exit status, Argo recovery, protected completion marker | Use the separately approved UAT recovery source; do not reverse-copy UAT to prod |

### Customer movement between cells

Automated cell movement remains outside scope. The future two-phase procedure
is documented in [Customer cell migration](operations/cell-migration.md).
The environment-wide customer database stays in place.

<!-- pagebreak -->

## 5. What remains unverified

| Capability | Local status | Remaining cloud evidence |
|---|---|---|
| Terraform roots and OPA gate | Format/validate/policy fixtures and workflow contract checked | Authenticated PR plans and exact-plan applies |
| Packer/Ansible handoff | Syntax, lint, manifest extraction, and interface tests | Private builder, published image, OS marker |
| GKE/Helm/GitOps | Helm/Kustomize render and hierarchy checks | Argo registration/reconciliation and workload health |
| Cloud Run/edge | Desired-state and cohort checks | KCC, serverless NEG, load balancer, DNS/TLS, Direct VPC/mesh traffic |
| PostgreSQL MIG | Terraform/Ansible contracts and synthetic operations | Stateful disk, replication, controlled failover/reseed, writer DNS |
| Onboarding/data refresh | Strict request schemas and scripts | Secret access, real database mutation, masking/restoration, completion marker |

Backups/snapshots, automatic database HA, customer cell movement, request
authentication, Cloud Armor, workload mTLS/authz, sidecar injection,
NetworkPolicy enforcement, and production secret sealing remain documented
future controls.

## 6. Rollout checklist

1. External organization/billing authority and bootstrap WIF are present.
2. Protected `main` requires PR review and local checks.
3. Post-merge environments restrict to `main` and require no extra approval.
4. Initial runner labels and private connectivity exist.
5. Reviewed configuration contains real non-secret values and no sensitive
   data.
6. PR checks and, after bootstrap, authenticated plan/OPA are green.
7. Merge starts `platform-rollout.yml` without manual dispatch.
8. `rollout-gate` is green and all applicable upstream jobs show success or
   intentional classification skip.
9. Protected GCS holds state/evidence/interfaces; GitHub artifacts do not.
10. Cloud-only gaps above are validated before production acceptance.
