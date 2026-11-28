# Independent validation report

Baseline implementation artifact snapshot: `5ae2b27c1344ff21052b46e6a497405e350c608ad2b5205043d26483b5d3f2cd`.

Repaired implementation artifact snapshot: `6a1e9b92e35f1c05d3dc754c55d0ca493724b04d49b391772e2c30e7e131c5b7`.

Validation was local and non-mutating with respect to implementation paths. No GCP credentials were used; no Terraform plan/apply, Packer image build, cluster registration, DNS change, or deployment was attempted. Official OPA 1.9.0 and Packer 1.14.2 binaries/plugins were downloaded only under `/tmp` to match the public workflow. Generated Terraform initialization directories were not treated as artifacts.

## Final narrow revalidation - clean

The implementation-plan stable source command exactly reproduced `1e11e4dcb76ccef908d936f412eb75aa301c7cce26b5fffd51260ed7562d559a`. Its exclusions are limited to Git/generated Terraform data, mutable coordination/review evidence, and the byte-unstable generated Helm dependency archive; all implementation, workflows, policies, user documentation, diagrams, source charts, and lock files remain covered.

The previously accepted direct-workflow WIF P1 is closed:

- `.github/workflows/authenticated-plan.yml`, `packer-image.yml`, `platform-bootstrap.yml`, and `ansible-runtime.yml` are ordinary direct workflows; none declares `workflow_call`.
- The provider maps `google.subject`, repository, ref, and `attribute.workflow_ref = assertion.workflow_ref`. Its condition requires the exact repository, `refs/heads/main`, exact workflow path/ref, and protected-environment subject. Each service-account binding uses the exact subject principal rather than a repository-wide principal set.
- The output contract is exactly the six fields `{identity, environment, workflow_ref, ref, subject, principal}`. Terraform `main.tf`, `outputs.tf`, live workflow consumers, and pipeline consumers contain no `job_workflow_ref` dependency. That string remains only in the explicit negative fixture, assertions which reject it, and explanatory documentation.
- The Terraform-owned realistic fixture exits `0` with **5 allow and 5 deny** cases. The denies cover missing `workflow_ref`, a `job_workflow_ref`-only token, cross-purpose identity use, an untrusted ref, and a wrong environment. The Pipeline validator additionally constructs and rejects the wrong-workflow case, so missing/job-only/ref/environment/workflow/cross-purpose failure modes are all exercised.

### Narrow command ledger

| Classification | Exact command/evidence | Outcome |
|---|---|---|
| Stable source snapshot | Implementation-plan sorted `find ... | shasum -a 256` command | Exact hash `1e11e4dcb76ccef908d936f412eb75aa301c7cce26b5fffd51260ed7562d559a`. |
| Terraform-owned OIDC model | `ruby terraform/roots/platform/foundation/tests/validate-github-oidc-claims.rb` | Exit `0`: `PASS (5 allow, 5 deny)`. Validates mapping, conditions, exact six-field output, absence of a live `job_workflow_ref` dependency, and realistic claims. |
| Pipeline WIF boundary | `ruby scripts/ci/validate-wif-boundaries.rb` | Exit `0`: exact five purpose tuples, exact protected environments, six-field output, consumer stale-field scan, fixture agreement, required denies, and constructed wrong-workflow denial pass. |
| Protected Pipeline contracts | `bash scripts/ci/validate-pipeline.sh` | Exit `0`: WIF, action pins, KCC/edge gates, five protected runtime operations, and positive/negative contracts pass without dispatching a workflow. |
| Aggregate local gate | `PATH=/tmp/ia-packer-1.14.2:/tmp:$PATH PACKER_PLUGIN_PATH=/tmp/ia-packer-plugins scripts/validate.sh` | Exit `0`: safety, Pipeline/WIF, 19 shell scripts, 199 YAML plus JSON, Terraform format, Packer syntax, Helm two-customer render, OPA 3/3 plus allow/deny/unknown, and 49 GitOps Kustomizations pass. Provider-backed Terraform and native Ansible are explicitly skipped by this invocation; their prior pinned 30/30 and lint/syntax evidence remains valid because those implementation paths did not change. |
| Prompt-log completeness | Heading/tool-field searches and entry-count check over `docs/prompt-log.md` | A001-A090 exist, including the requested repair/delegation history through A088 and the two final re-review delegations A089-A090. Every final entry records concrete tools; no `Tools actually used` field contains pending/TODO/TBD/unknown/awaiting/placeholder text. |
| Public/sensitive/cache safety | `bash scripts/ci/check-public-safety.sh`; explicit state/plan/manifest/kubeconfig/key/bytecode/cache directory and credential-token scans | Exit `0` and no matches. The previously generated Python bytecode and `.ansible` cache are gone; no `.terraform`, `__pycache__`, `.pytest_cache`, state, plan, real manifest, kubeconfig, key, or credential artifact remains. |

Prior R2 status-derived edge/DNS, R3 target-bound failover, R4 immutable action-pin, pinned native Ansible, OPA, Packer, Terraform 30-root, Helm, GitOps, and MIG-handoff evidence remains valid: the final repair changed the WIF claim contract, its fixtures/validators, directly affected documentation/fixtures, and coordination evidence, not those implementations. The aggregate gate nevertheless reconfirmed R2-R4 and the broader local integration. No authenticated Terraform plan, GCP API operation, real Packer build, deployment, DNS mutation, database operation, or other cloud action ran. Mermaid rendering remains an external tooling gap, not a source-structure failure.

**Disposition:** snapshot `1e11e4dc...` is clean for all locally available and requested static/synthetic checks. Only explicitly cloud-backed behavior and native Mermaid rendering remain unverified.

## Final targeted revalidation snapshot

The coordinator's stable source-snapshot command, which excludes the byte-unstable generated Helm dependency archive in addition to coordination/review records and generated Terraform directories, reproduced `c495fba07f69fa322171931ba043c130da4b86923fecbbaa178e283f60e8b278`. The source library chart, lock file, workflows, implementation, documentation, diagrams, and validation scripts remain inside that hash boundary.

### Accepted P1 - direct-workflow WIF trust used the wrong OIDC claim

The targeted review found that the five privileged GitHub Actions entry points are ordinary workflows, not reusable `workflow_call` jobs. GitHub's direct-workflow identity claim is `workflow_ref`; `job_workflow_ref` is the reusable-workflow claim and therefore cannot be the trust anchor for these entry points. Snapshot `c495fba0...` mapped and conditioned on `assertion.job_workflow_ref`, so a legitimate protected direct workflow could fail federation even though the synthetic boundary validator passed. Expected behavior is an exact five-way tuple over repository, protected environment subject, main-branch ref, and exact `workflow_ref`, with cross-purpose, wrong-environment, wrong-workflow, missing-claim, and feature-branch denials. The coordinator accepted this as P1 and routed a repair. Because implementation changed after the recorded snapshot during this validation turn, that repair requires a new stable hash and a narrow independent rerun of the provider condition, fixtures, outputs, documentation, Terraform validation, WIF boundary validator, pipeline validator, and aggregate gate.

### Final targeted command ledger

| Classification | Exact command/evidence | Outcome |
|---|---|---|
| Static snapshot | Stable sorted `find ... -not -path './helm/charts/product-backend/charts/*' ... | shasum -a 256` command recorded in the implementation plan | Exact source hash `c495fba07f69fa322171931ba043c130da4b86923fecbbaa178e283f60e8b278` reproduced. The archive exclusion is limited to generated Helm dependency output. |
| Native Ansible static | Pinned `ansible-core==2.17.7` syntax checks for all eight `ansible/playbooks/*.yml`, using the synthetic inventory and pinned collection directory | All eight exit `0`; only expected runtime-created-group warnings appear. |
| Native Ansible lint | `ansible-lint ansible` with pinned `ansible-lint==24.10.0` and `ansible-core==2.17.7` | Exit `0`: `0 failure(s), 0 warning(s)` across 44 files. The prior 69-finding P1 is closed. |
| Static/synthetic aggregate | `PATH=/tmp/ia-packer-1.14.2:/tmp:$PATH PACKER_PLUGIN_PATH=/tmp/ia-packer-plugins scripts/validate.sh` | Exit `0`: safety, protected-operation contracts, KCC contexts, immutable action pins, WIF synthetic tests, shell/YAML/JSON, Terraform format, Packer, Helm, OPA, 49 GitOps Kustomizations, placement/interface/edge negatives, and product checks pass. Native Ansible was independently run above because the aggregate expects collections in the repository-local CI install path. |
| Backend-disabled Terraform | `CI_TERRAFORM_VALIDATE=1 scripts/ci/validate-terraform.sh` with read-only public registry access | Exit `0`: format plus exactly 30 modules/roots initialized with `-backend=false` and validated. This is not a plan and used no GCP credentials. |
| Pipeline/WIF/GitOps/safety | `bash scripts/ci/validate-pipeline.sh`; `ruby scripts/ci/validate-wif-boundaries.rb`; `bash gitops/verify.sh`; `bash scripts/ci/check-public-safety.sh` | Each exits `0` on the recorded snapshot. The WIF pass is not sufficient evidence for the accepted claim-selection defect because the validator encoded the same incorrect `job_workflow_ref` assumption. |
| Prompt-log completeness | Exact tool-record search over `docs/prompt-log.md` through A076 | Every delegation has a concrete `Tools actually used` record; no tools field contains pending/TODO/TBD/unknown/awaiting/placeholder text. Matches elsewhere are literal historical prompt content, not reporting placeholders. |
| Static docs/diagrams | Aggregate documentation, resource-name, cluster-set, GitOps, and diagram structural checks | User documentation and the three GKE/Cloud Run/MIG Mermaid sources remain aligned with the 12-cluster, three-runtime implementation. A native Mermaid renderer is still unavailable locally. |
| Artifact/credential scan | `scripts/ci/check-public-safety.sh`; explicit state/plan/manifest/kubeconfig/key/token/cache scans | Safety script exits `0` and no state, plan, real manifest, kubeconfig, key, or credential token is present. The explicit cache scan found generated `ansible/filter_plugins/__pycache__/platform_network.cpython-312.pyc`, `platform_network.cpython-314.pyc`, and an empty `.ansible/` directory; these are non-sensitive but must be removed and rescanned before submission. |
| Authenticated/cloud-backed | Not run | No Terraform plan/apply, GCP API check, Packer build, deployment, DNS mutation, database operation, or protected workflow dispatch ran. |

The R2 two-phase status-derived edge/DNS contract, R3 target-bound `PROMOTE:<db-cluster>:<managed-instance-id>` confirmation, R4 exact action SHA pins with semantic-version comments, and R5 prompt-log tool records all pass their targeted local checks on the recorded snapshot. Submission readiness remains blocked only by the accepted WIF claim repair and its narrow revalidation, generated-cache cleanup/rescan, and the explicitly external cloud-backed checks.

## Revalidation of repaired snapshot

The coordinator's exact implementation hash command, excluding only `.git`, generated `.terraform` trees, workstream/prompt/plan coordination records, and mutable validation/review reports, reproduced `6a1e9b92e35f1c05d3dc754c55d0ca493724b04d49b391772e2c30e7e131c5b7`. The assignment PDF was re-rendered and its complete single page was visually inspected.

### Residual P1 - Public strict CI fails native Ansible lint

All eight playbooks pass `ansible-playbook --syntax-check` with the synthetic inventory and the exact pinned Ansible/collection versions. However, `ansible-lint ansible` with repository-pinned `ansible-lint==24.10.0` exits `2`: **69 fatal failures on 44 files**.

| Rule | Failures |
|---|---:|
| `partial-become[task]` | 16 |
| `name[play]` | 2 |
| `var-naming[no-role-prefix]` | 38 |
| `no-changed-when` | 4 |
| `no-handler` | 1 |
| `run-once[task]` | 8 |

This is submission-blocking because `.github/workflows/pr-validation.yml` installs the exact pinned requirements and `scripts/ci/validate-ansible.sh` runs `ansible-lint ansible` whenever the executable is present. Expected behavior is either compliant Ansible or a narrowly justified repository lint configuration for intentional shared-contract variables/coordination tasks, while genuine privilege/idempotency findings are fixed rather than suppressed.

### Closed baseline P1 findings

- **OPA:** official OPA 1.9.0 reports `PASS: 3/3`; evaluator exit codes are allow `0`, deny `1`, unknown `1`.
- **Packer:** official Packer 1.14.2 exits zero for init, format check, and syntax-only validation with pinned plugins 1.1.6/1.2.9. No image build ran.
- **Terraform validation discovery:** the repaired script validates exactly 30 repository configurations with `-backend=false` and exits zero; generated modules are not added to the target set.

### Revalidation command ledger

| Classification | Exact command/evidence | Outcome |
|---|---|---|
| Static snapshot | Coordinator-provided sorted `find ... | shasum` command and exclusion set | Exact repaired hash reproduced. |
| Static/synthetic aggregate | `PATH=/tmp/ia-packer-1.14.2:/tmp:$PATH PACKER_PLUGIN_PATH=/tmp/ia-packer-plugins scripts/validate.sh` | Exit `0` after read-only Packer plugin download: public safety; five protected runner operations and denies; KCC coverage/ambiguity; 19 shell scripts; 196 YAML plus JSON; Terraform format; Packer; Helm; OPA; 48 Kustomizations; GitOps negatives and interfaces all passed. Native Ansible was skipped by this aggregate command because it is not installed globally. |
| Backend-disabled Terraform | `CI_TERRAFORM_VALIDATE=1 scripts/ci/validate-terraform.sh` | Exit `0`; formatting plus exactly 30 modules/roots initialized with backends disabled and validated. This was not an authenticated plan. |
| Native OPA synthetic | `opa test ...`; `policy/bin/evaluate.sh` for allow/deny/unknown | Unit exit `0`; fixture exits `0/1/1`. Intentional deny and mandatory unknown now fail non-zero. |
| Native Packer static | `packer init`; `packer fmt -check`; `packer validate -syntax-only ...` | Exit `0/0/0`; manifest extractor also exits zero. No builder started. |
| Native Ansible static | Eight `ansible-playbook ... --syntax-check` commands | All eight pass with expected warnings for groups dynamically created during execution. |
| Native Ansible lint | `ansible-lint ansible` with pinned 24.10.0 | Exit `2`; 69 fatal findings. Residual P1. |
| Helm synthetic | `bash helm/verify.sh` plus independent layered `helm template` for both customers | Exit `0`. Customer201 Service/Deployment `customer201-product-a`, version 4.2.0, digest `a...`, cobalt/premium; customer202 `customer202-product-a`, version 4.1.3, digest `b...`, graphite/standard. |
| GitOps synthetic/static | `bash gitops/verify.sh` | Exit `0`: 48 Kustomizations in aggregate, four placement/capacity/cohort negative fixtures, exact Karpenter taint/toleration, Helm v2 mesh names, runner labels, ExternalDNS identities, live consumers, and tuple checks. |
| Live-interface negative | `assert-live-interface.rb` without `--allow-synthetic` against rendered fixture metadata | Exit `1` as required: `synthetic interface values are not deployable`. |
| KCC synthetic | `ruby scripts/ci/validate-kcc-contexts.rb` | Exit `0`: four cell plus four environment-edge contexts and ambiguity rejection. |
| Protected Pipeline synthetic | `bash scripts/ci/validate-pipeline.sh` | Exit `0`: post-MIG-change, failover, endpoint update, reseed, and customer onboarding allow cases plus malformed/missing/mismatched/non-prod denies. No operation executed because validate-only mode was used. |
| Cross-tool Ansible/Terraform | `ruby ansible/tests/verify_contracts.rb` | Exit `0`: exact disk by-id path and distinct replication/client CIDRs agree. |
| Public safety | `scripts/ci/check-public-safety.sh` plus explicit generated-artifact/credential scans | Exit `0`; no state, binary/JSON plan, real manifest, kubeconfig, private key, or credential-token artifact found. |
| Authenticated plan / cloud-backed | Not run | No credentials or cloud authorization; zero GCP reads/mutations, image builds, database operations, bootstrap actions, deployments, or DNS changes. |

### Exact repaired runtime handoffs

- Packer invokes only `ansible/playbooks/image-build.yml`, whose four roles are `base_hardening`, `postgresql_packages`, `image_agents`, and `image_marker`. Runtime-only secrets, customer data, topology, disks, replication, and roles are excluded from the image.
- The sample manifest extractor returns `projects/acme-platform-example/global/images/platform-postgresql-16-v20261124-01`. All four dev/stage/UAT/prod database tfvars examples contain that exact string. Each database root passes it as `image_self_link`; the instance-template boot disk uses `source_image = var.image_self_link`; the MIG version consumes that template ID. Target size is two, the stateful `postgres-data` disk uses `NEVER`, and updates are operator-controlled `OPPORTUNISTIC` plus `RECREATE`.
- Post-creation/runtime Ansible uses `/dev/disk/by-id/google-postgres-data`; separates primary-subnet replication CIDRs from GKE pod client CIDRs; discovers roles using `pg_is_in_recovery()`; maintains the private writer DNS record; and exposes confirmation-gated post-MIG, failover, endpoint-update, reseed, and customer-onboard paths. The protected wrapper synthetic tests exercise only validation/command selection, not a database.
- Terraform/GitOps use the exact bootstrap taint `platform.example.com/bootstrap=true:NO_SCHEDULE`; the controller tolerates the equivalent Kubernetes spelling `NoSchedule`. Both platform and workload ExternalDNS charts use KSA `external-dns`; synthetic interface ConfigMaps are excluded from live Kustomizations.
- Mesh routes target the repaired Helm v2 service names `customer201-product-a.customer201.svc.cluster.local` and `customer202-product-a.customer202.svc.cluster.local`.

### Environment/runtime coverage and remaining external blockers

Dev/stage/UAT/prod retain `1/1/2/8` cell roots and 12 matching GitOps cluster references. Every environment has an independent database/MIG root. Production supplies the concrete integrated GKE/Helm, Cloud Run/serverless-NEG/edge, and PostgreSQL MIG example; lower environments use the same reusable contracts with on-demand customer/Cloud Run placement, as approved. The product catalog demonstrates the repeatable pattern with one product and two independently versioned/configured customers rather than copying 15-20 products.

The repository still cannot prove authenticated Terraform plans, Google IAM/API acceptance, Packer image publication, Argo/Config Connector/ExternalDNS reconciliation, Karpenter provisioning, Cloud Run/load-balancer/mesh traffic, PostgreSQL disk/replication/failover/onboarding behavior, or deployment. Exact reproduction requires separately authorized protected workflows. Mermaid source structure is validated, but an actual Mermaid renderer remains unavailable locally.

### Revalidation disposition

The three original P1 findings are closed, and all requested repaired synthetic/static gates pass except native Ansible lint. Snapshot `6a1e9b92...` is therefore **not submission-ready** until the Ansible owner repairs or narrowly configures the 69 fatal lint findings and the affected native syntax/lint and aggregate public-CI-equivalent checks are independently rerun. Cloud-backed behavior remains explicitly unverified rather than failed.

## Findings

### P1 - OPA tests do not parse and deny evaluation exits successfully

- `opa test policy/guardrails.rego policy/guardrails_test.rego --verbose` with OPA 1.9.0 exits `1`: `policy/guardrails_test.rego:91: rego_parse_error: unexpected with keyword` at `count(deny with input as allow_plan)`.
- `policy/bin/evaluate.sh policy/fixtures/allow.json` exits `0`, as expected.
- The same evaluator exits `0` for both `deny.json` and `unknown.json`, despite printing ten violations from each fixture. `opa eval --fail` does not fail merely because the defined Boolean query evaluates to false.
- Expected behavior: native tests compile and pass; the evaluator exits zero only for an empty deny set and non-zero for deny and mandatory-unknown fixtures. Until fixed, the authenticated plan policy gate is ineffective.

### P1 - The pinned Packer template cannot initialize or validate

- With official Packer 1.14.2, `packer fmt -check packer/postgresql` exits `3` and lists `example.pkrvars.hcl` and `postgresql.pkr.hcl`.
- `packer init packer/postgresql` and `packer validate -syntax-only -var-file=packer/postgresql/example.pkrvars.hcl packer/postgresql` each exit `1` with 14 `Invalid validation error message` diagnostics from `variables.pkr.hcl`. The messages start with lowercase variable names, but Packer requires a sentence starting with an uppercase letter and ending in punctuation.
- Expected behavior: the pinned workflow version passes init, format check, and syntax-only validation before an authenticated image build can be approved.

### P1 - Terraform validation can enumerate downloaded modules as repository roots

- `CI_TERRAFORM_VALIDATE=1 scripts/ci/validate-terraform.sh` first failed without network because registry DNS was unavailable.
- A clean retry with read-only public dependency access validated `terraform/modules/environment-foundation` and `terraform/modules/gke-standard`, then attempted `terraform/modules/gke-standard/.terraform/modules/cluster` and failed with `Provider dependency changes detected` because the downloaded module lock was read-only.
- The loop streams an unpruned `find terraform/modules terraform/roots -type f -name '*.tf'` while `terraform init` creates `.terraform/modules/**`, so generated dependencies can enter the work queue nondeterministically. Concurrent validation in a shared worktree makes the problem more likely.
- Expected behavior: snapshot only repository-owned configuration directories before initialization and prune every `.terraform` subtree. A clean rerun must account for all intended configurations without validating downloaded modules.

## Command and evidence ledger

| Classification | Command | Outcome |
|---|---|---|
| Static/local orchestrator | `scripts/validate.sh` | Exit `0`: public-safety check, Bash syntax for 16 scripts, Ruby/Psych parse of 177 YAML files, JSON parsing, Terraform formatting, Helm verification, 47 Kustomize renders, and one GitOps Helm chart passed. It explicitly skipped provider-backed Terraform, native Ansible, Packer, and OPA. |
| Backend-disabled Terraform init/validate | `CI_TERRAFORM_VALIDATE=1 scripts/ci/validate-terraform.sh` | Exit `1`; two top-level configurations validated before the generated-module enumeration defect stopped the run. This is not evidence that all configurations validated. |
| Synthetic Helm | `bash helm/verify.sh` | Exit `0`; chart dependency build, two lints/schema validations/renders, immutable-digest checks, configuration differences, and negative schema cases passed. |
| Synthetic Helm, independently rendered | `helm template` with product, prod environment, ring-01, cell-01, and customer layers | Exit `0`. `customer201`: product-a `4.2.0`, digest `sha256:aaaa...`, cobalt/premium. `customer202`: product-a `4.1.3`, digest `sha256:bbbb...`, graphite/standard. Namespaces and release boundaries are distinct. |
| Static/synthetic GitOps | `scripts/ci/validate-gitops.sh` through the orchestrator | Exit `0`; all 47 Kustomizations rendered and the pinned Karpenter chart lint/render passed without a cluster. |
| Native OPA synthetic tests | `opa test policy/guardrails.rego policy/guardrails_test.rego --verbose` | Exit `1`; parse failure described above. |
| Native OPA fixture evaluation | `policy/bin/evaluate.sh policy/fixtures/{allow,deny,unknown}.json` | Exit codes `0/0/0`; deny and unknown printed violations but incorrectly succeeded. |
| Native Packer static validation | `packer fmt -check`, `packer init`, and `packer validate -syntax-only ...` | Exit codes `3/1/1`; failures described above. No builder started. |
| Synthetic Packer manifest | `packer/postgresql/scripts/read-image-reference.sh packer/postgresql/examples/packer-manifest.example.json` | Exit `0`; exact output `projects/example-platform-12345/global/images/platform-postgresql-16-v20261124-01`. |
| Static Ansible | Repository orchestrator YAML parsing and boundary scans | All 28 Ansible YAML files are included in the successful YAML parse. Native syntax/lint did not execute because `ansible-playbook` and `ansible-lint` are not installed. |
| Static workflow review | Ruby/Psych workflow parsing plus public-safety/mutation scan | Workflow YAML parses; public-safety exits `0`. Workflows were not triggered and actionlint is unavailable. Protected Packer workflow contains the expected gated `packer build`; public PR workflow does not run cloud mutation. |
| Static public-artifact safety | `scripts/ci/check-public-safety.sh` | Exit `0`; no forbidden state, plans, real manifests, credentials, kubeconfigs, or workflow artifact uploads detected. |
| Actual authenticated Terraform plan | Not run | Blocked by absent authorized GCP identity/backend and explicitly outside this local phase. |
| Cloud-backed checks | Not run | No cloud authorization was provided; zero GCP resources were read or changed. |

## Managed instance group trace

1. `packer/postgresql/postgresql.pkr.hcl` invokes only `ansible/playbooks/image-build.yml`. The baked roles are `base_hardening`, `postgresql_packages`, `image_agents`, and `image_marker`. The playbook rejects runtime secrets, customer definitions, and primary-node selection; it does not initialize the data directory.
2. The Packer manifest writes `custom_data.image_self_link` as `projects/<image-project>/global/images/<immutable-name>`. The extractor selects exactly one build in the last run and returns only that validated exact image reference. Its checked-in fixture passes.
3. Each environment database root accepts `postgres_image_self_link`, passes it explicitly as module `image_self_link`, and publishes it again. The Terraform variable regex rejects image-family paths.
4. `google_compute_instance_template.postgresql` sets the boot disk `source_image` to that exact input. `google_compute_region_instance_group_manager.postgresql.version.instance_template` consumes the resulting template ID, has target size two, persistent `postgres-data` with delete rule `NEVER`, redistribution disabled, and `RECREATE` replacement.
5. Terraform contains no database startup-script configuration. After instances exist, the protected shared runner filters dynamic inventory by project, environment, component, and DB-cluster labels; it invokes `runtime-configure.yml` with the exact intended initial-primary managed-instance name. Runtime roles mount/initialize the data disk and configure the primary/replica. Customer databases, maintenance, and manual failover are separate runner operations.
6. This proves the static/synthetic interface, not a published image or applied MIG. The Packer manifest fixture and Terraform tfvars fixture use different documentation-safe project/image names, so literal value propagation is performed by the protected pipeline/operator contract rather than demonstrated by one shared checked-in fixture.

## Environment and runtime coverage

- Terraform contains foundation, database, and cell roots for dev, stage, UAT, and prod. Cell counts are `1/1/2/8`; each environment has one database/MIG root.
- GitOps contains 12 cluster references: four lower-environment and eight production references.
- The integrated production example concretely covers all three runtimes: product backend Helm/GKE workload, two Cloud Run revision-cohort services plus serverless NEGs, and the PostgreSQL MIG module/root. Dev/stage/UAT contain the reusable foundation/cell/database contracts and on-demand GitOps placement structure; concrete Cloud Run/customer releases are intentionally production-only examples rather than claims of deployed lower-environment services.
- The 15-20 product requirement is represented as a repeatable catalog/chart pattern with one concrete synthetic product, not 15-20 copied product manifests.
- Three separate Mermaid source diagrams exist and contain one graph each. Structural evidence exists, but rendered Mermaid validation remains blocked by the absent renderer.

## Blockers and exact reproduction

- Ansible native check: install the pinned files, then run `ANSIBLE_CONFIG=ansible/ansible.cfg ANSIBLE_COLLECTIONS_PATH=ansible/.collections ansible-playbook -i ansible/inventories/synthetic/hosts.yml ansible/playbooks/<playbook>.yml --syntax-check` for every playbook and `ansible-lint ansible`. No GCP credentials are needed for syntax/lint.
- Terraform after the owner fix: from a clean generated-cache state, run `CI_TERRAFORM_VALIDATE=1 scripts/ci/validate-terraform.sh` with public registry/GitHub access. It must use `-backend=false`, count only repository configurations, and report the exact total.
- OPA after the owner fix: run `opa test policy/guardrails.rego policy/guardrails_test.rego --verbose`; then require allow exit `0`, deny non-zero, and unknown non-zero through `policy/bin/evaluate.sh`.
- Packer after the owner fix: run `packer init packer/postgresql`, `packer fmt -check packer/postgresql`, and `packer validate -syntax-only -var-file=packer/postgresql/example.pkrvars.hcl packer/postgresql` with Packer 1.14.2. Do not run `packer build` locally.
- Workflow lint: run `actionlint .github/workflows/*.yml`; do not dispatch protected workflows during local validation.
- Authenticated plan: use the protected WIF job to initialize the selected root/backend, create `tfplan`, render `tfplan.json`, evaluate fixed OPA policy, and retain neither plan artifact publicly. This was not run.
- Cloud-backed verification requires separately authorized projects, VPC, clusters, image factory, DNS/certificate resources, and protected runners. Reconcile/apply/build/deploy commands remain prohibited in this phase.

## Initial disposition

The integrated repository is not submission-ready at this baseline because the public strict checks would fail in OPA and Packer, and Terraform validation is nondeterministic. Helm, GitOps rendering, public-safety checks, the static MIG handoff, four-environment structure, and synthetic two-customer version/configuration behavior are independently evidenced. The three accepted P1 findings must be fixed by their owners and independently rerun before final acceptance.
