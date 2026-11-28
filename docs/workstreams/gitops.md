# GitOps checkpoint

Owner: `/root/gitops_agent`

- Completed work: reread `AGENTS.md`, the GitOps implementation-plan section, and accepted `terraform-gitops-helm.md`; inspected the worktree; verified current Config Connector shapes for `RunService`, `ComputeRegionNetworkEndpointGroup`, `ComputeBackendService`, `ComputeURLMap`, and current Karpenter GCP `GCENodeClass`/`NodePool` APIs against upstream documentation.
- Files changed: `docs/workstreams/gitops.md`.
- Checks/results: no implementation files existed under `gitops/**`; accepted interface requires exact fully qualified network and subnetwork self-links and excludes credentials.
- Blockers: none. GCP/cluster reconciliation cannot be tested locally and will be recorded separately after offline rendering.
- Interface handoff consumed: the coordinator accepted `cluster_interface.karpenter_node_service_account_email` and `cluster_interface.pod_range_names` in `docs/interfaces/terraform-gitops-helm.md`; GitOps will use those values directly and will not derive identifiers.
- Files changed: `docs/workstreams/gitops.md`, `gitops/README.md`, `gitops/bootstrap/root-application.yaml`, `gitops/environments/**` top-level applications and kustomization.
- Checks/results: the protected-main environment layer now renders root children for dev, stage, UAT, and production; no cluster/GCP calls made.
- Interface handoff consumed: the coordinator accepted distinct `cluster_interface.karpenter_controller_service_account_email`; Karpenter controller Workload Identity will not reuse or derive the VM node service account.
- Completed work: environment/ring discovery and non-secret cluster references now cover dev, stage, two UAT cells, and eight production cells across four ordered rings; every cell selects registered clusters by environment/ring/cell/role labels.
- Files changed: `gitops/environments/**` ring and cell hierarchy, `gitops/platform/**`, `gitops/catalog/workload/karpenter/**`.
- Checks/results: Karpenter v0.8.2 API/chart shape and explicit node-GSA/pod-range interface are represented; rendering is pending until all referenced leaf directories exist.
- Blockers: none. Controller GSA contract was accepted; cloud reconciliation remains GCP-only.
- Next action: finish cluster/customer/product leaves and KCC edge/runtime resources, then render all Kustomizations.

## Completion checkpoint — 2026-11-24

- **Status:** completed locally; authenticated Argo CD, Kubernetes admission,
  Config Connector, ExternalDNS, Certificate Manager, Cloud Run, GKE, and GCP
  reconciliation remain environment checks.
- **Owned files changed:** `gitops/README.md`,
  `gitops/bootstrap/root-application.yaml`, and all 139 manifests/chart files
  beneath `gitops/catalog/**`, `gitops/environments/**`, and
  `gitops/platform/**`; this checkpoint is the only changed file outside the
  owned `gitops/**` tree. The exact 141-file implementation inventory is
  reproducible with `find gitops -type f | sort`.
- **Completed work:** implemented the protected-main apps-of-apps-of-apps
  hierarchy `root -> environment -> ring -> cell -> cluster -> customer ->
  product`; one dev cluster, one stage cluster, two UAT clusters, and eight
  production clusters across four two-cell rings; cluster-label
  ApplicationSets; per-customer Helm release boundaries; Config Connector
  Cloud Run revision cohorts, serverless NEGs/backends and central host URL
  map; central ExternalDNS and HTTPS edge resources; Karpenter controller on
  the managed bootstrap pool plus bounded application NodePool/GCENodeClass;
  quotas; and an internal mesh gateway.
- **Mesh evidence:**
  `gitops/environments/prod/rings/ring-01/cells/cell-01/clusters/prod-r01-c01-gke-01/runtime/mesh/customer201-route.yaml`
  and `customer202-route.yaml` each require the customer-specific internal
  host and `/product-a/api` path before routing to that customer's product
  service. The gateway is internal-only in `runtime/mesh/internal-gateway.yaml`.
- **Edge boundary:** `gitops/environments/prod/edge/certificate-proxy.yaml`
  references the bounded, pre-existing GCP-managed Certificate Manager map
  `prod-products-managed`; this repository stores no certificate key material.
  `gitops/environments/prod/edge/dns-endpoint.yaml` intentionally contains the
  documentation IP `203.0.113.10`. The authenticated deployment overlay must
  replace it with `ComputeAddress.status.address` before sync. Public CI does
  not reconcile DNS or certificates. The desired state also assumes retained
  Cloud Run revision `prod-r01-c01-product-a-v3-a1b1` exists before the
  combined v3/v4 steady-state manifest is reconciled; the two-stage promotion
  is documented in `gitops/README.md`.
- **Interfaces consumed:** accepted
  `docs/interfaces/terraform-gitops-helm.md` and
  `docs/interfaces/helm-gitops-pipeline.md`/`helm/contract.yaml`. The
  normalized Terraform handoff now matches all GitOps records: 12
  `cluster_id` values and all 12 environment/ring/cell tuples compare equal.
  Cloud Run Direct VPC egress uses complete network/subnetwork self-links, and
  GitOps does not derive GCP identity or network identifiers.
- **Final bootstrap/pipeline handoff:** register every Argo cluster Secret with
  labels `platform.example.com/environment`, `ring`, `cell`, `cluster-id`, and
  `role=workload` (or `platform` for the central cluster), and non-secret
  annotations `platform.example.com/project-id`, `region`,
  `karpenter-controller-gsa`, `karpenter-node-gsa`, `subnetwork`, and
  `pod-range`. Populate `pod-range` from the single current value in
  `cluster_interface.pod_range_names`; fail registration if the list is empty
  or has more than one value until the annotation contract is extended. Bind
  the Terraform controller GSA to the fixed KSA
  `karpenter-system/karpenter`. Seed
  `gitops/bootstrap/root-application.yaml` only after controllers/CRDs and
  registrations exist. Use `bash helm/verify.sh` as the Helm consumer check.
- **Verification:** `ruby -e 'require "yaml"; ... YAML.load_stream(...)'`
  parsed 138 non-template YAML files; the loop
  `find gitops -name kustomization.yaml ... kustomize build "$dir"` built all
  47 Kustomizations; `helm lint gitops/catalog/workload/karpenter-chart` and
  `helm template karpenter-capacity gitops/catalog/workload/karpenter-chart`
  passed; `bash helm/verify.sh` passed lint/schema/render checks for
  customer201 and customer202; counts are eight production and 12 total
  cluster references; scans for private-key/secret fields, mutable
  `latest`/`main` image tags, and unpadded ring labels returned no matches.
  Ruby cross-checks of Terraform output text against the GitOps
  `cluster-reference.yaml` files reported `cluster_id interface match: 12`
  and `placement interface match: 12`.
- **Deferred, not claimed:** Cloud Armor, request authentication, workload
  mTLS/authz, sidecar injection, NetworkPolicy enforcement, and production
  secret sealing/external-secret lifecycle.
- **GCP-only checks:** Argo cluster registration and ApplicationSet
  instantiation; CRD admission against the installed Argo, Config Connector,
  ExternalDNS, mesh, and Karpenter versions; Workload Identity; Karpenter node
  creation/disruption; Cloud Run revision/tag reconciliation; Direct VPC
  egress; load-balancer host routing; managed-certificate activation; DNS
  reconciliation; internal mesh routing; and promotion/rollback against real
  cells. No cloud-changing command was run.
- **Blockers:** none for the repository implementation.
- **Interface changes:** Terraform changed environment-root
  `cluster_registration.cluster_id` from cell-only identifiers to the
  accepted zero-padded GitOps identifiers; affected consumers are bootstrap,
  GitOps, Helm placement values, and pipeline registration. GitOps and
  Terraform were revalidated after the change.
- **Handoff:** the smallest consumer artifacts are
  `gitops/bootstrap/root-application.yaml`, `gitops/README.md`, the cluster
  Secret label/annotation contract above, and `bash helm/verify.sh`.

## Independent-review repair checkpoint — 2026-11-25

- **Status:** completed locally. Findings H2, H3, H6, H7, M1, M2, M3, and L1
  were repaired in the GitOps-owned paths; Pipeline, Diagrams, Documentation,
  and the coordinator were notified of the changed live-interface mechanism.
- **Owned files changed:** `gitops/README.md`, `gitops/verify.sh`,
  `gitops/platform/{project.yaml,kustomization.yaml,karpenter-controller-appset.yaml,external-dns-application.yaml,workload-external-dns-appset.yaml,mesh-applications.yaml,runner-applications.yaml}`,
  `gitops/platform/runners/{kustomization.yaml,namespaces.yaml,identities-quotas.yaml,pools.yaml}`,
  `gitops/tools/{assert-live-interface.rb,render-cell-interface.rb,render-cluster-metadata.rb,render-platform-cluster-metadata.rb,render-platform-interface.rb,render-runner-interface.rb,validate-placement.rb}`,
  `gitops/tests/fixtures/negative-cases.yaml`, all files under
  `gitops/interface-values/fixtures/`, the 12 cell `kustomization.yaml` files
  under `gitops/environments/{dev,stage,uat,prod}/rings/`,
  `gitops/environments/prod/rings/ring-01/cells/cell-01/{kcc-appset.yaml,kcc/cloud-run-product-a.yaml}`,
  and the product/mesh ApplicationSets and routes under
  `gitops/environments/prod/rings/ring-01/cells/cell-01/clusters/prod-r01-c01-gke-01/`.
  Synthetic `interface-values.yaml` files were removed from live directories;
  their exact expected values now live only under
  `gitops/interface-values/fixtures/expected/`. This checkpoint is the only
  changed file outside `gitops/**`.
- **Completed work:** aligned the Karpenter controller toleration to the exact
  Terraform bootstrap taint; installed pinned Istio base/istiod/gateway
  applications; changed routes to Helm v2 Service DNS and host-plus-path
  matching; added platform-public and per-workload-private ExternalDNS with the
  exact `external-dns/external-dns` KSA; added isolated ARC runner pools with
  exact workflow labels; split Argo projects; added negative placement,
  capacity, cohort, tuple, mesh, runner, and interface checks; and excluded all
  synthetic interface records from live Kustomizations.
- **Live interface mechanism:**
  `gitops/tools/render-platform-cluster-metadata.rb` and
  `gitops/tools/render-cluster-metadata.rb` render non-secret labels and
  annotations from authenticated Terraform outputs. Bootstrap merges that
  metadata into its Argo cluster Secrets, then runs
  `gitops/tools/assert-live-interface.rb` without `--allow-synthetic` before
  seeding the root application. Root-tracked ApplicationSets consume those
  Secret annotations directly. ConfigMap-shaped renderer output is a transport
  record and is not applied to Kubernetes. The three other interface renderers
  and all checked-in interface values are fixture-only.
- **Config Connector placement:** one operator runs on central platform GKE.
  Bootstrap creates one namespaced `ConfigConnectorContext` there per active
  KCC namespace; the implemented Cloud Run example uses
  `kcc-prod-r01-c01`. Workload clusters do not install Config Connector.
- **DNS and mesh handoff:** public ExternalDNS runs on platform GKE, watches
  `DNSEndpoint` CRs, and uses Terraform's public zone/GSA. Private ExternalDNS
  runs in every workload cluster, watches the internal gateway `Service`, and
  uses that cell's private zone/GSA. Its generated FQDN is
  `mesh-gateway.<cell>.<environment>.<private-zone>` (fixture:
  `mesh-gateway.cell-01.prod.internal.`). Istio charts are `base`, `istiod`,
  and `gateway` version `1.32.0`; the release/gateway Service is
  `cell-gateway` in `istio-system`, and the `Gateway` is `cell-internal`.
- **Interfaces consumed:** accepted
  `docs/interfaces/terraform-gitops-helm.md` v2 and Helm v2 Service name
  `<customer>-<product>`. No accepted contract field changed. The operational
  handoff changed from Git-tracked/synthetic ConfigMap replacements to
  bootstrap-owned live Argo cluster-Secret annotations; known consumers are
  Pipeline bootstrap, Diagrams, Documentation, and integration validation.
- **Verification:** `bash gitops/verify.sh` passed all positive and negative
  checks, both Terraform metadata renderers, the deployability gate in
  synthetic-fixture mode, every ApplicationSet annotation source, exact KSA
  and runner-label contracts, the Terraform taint/toleration cross-check, and
  fixture exclusion. Ruby parsed 151 non-template GitOps YAML files.
  `kustomize build` passed for all 48 Kustomizations. `helm lint
  gitops/catalog/workload/karpenter-chart` and `helm template
  karpenter-capacity gitops/catalog/workload/karpenter-chart` passed. `bash
  helm/verify.sh` passed lint, schema, and renders for customer201 and
  customer202.
- **Blockers:** none locally. GCP-only checks remain central Config Connector
  context reconciliation, Argo cluster registration/ApplicationSet expansion,
  CRD admission, Workload Identity, Karpenter provisioning/disruption, internal
  load-balancer and private DNS allocation, Cloud Run Direct VPC egress and
  host preservation, public DNS/certificate activation, and real ring
  promotion/rollback. No cloud-changing command was run.
- **Handoff:** Pipeline must render platform metadata from platform GKE plus
  platform-foundation outputs, render one workload record per cell, merge each
  record's labels/annotations into the matching bootstrap-owned Argo cluster
  Secret, pass the live gate, create central namespaced Config Connector
  contexts, and only then seed `gitops/bootstrap/root-application.yaml`.

## Residual R2 edge convergence checkpoint — 2026-11-26

- **Status:** completed locally. The authenticated edge path is fail-closed;
  no example project or documentation address remains in a Cloud Run or edge
  live Kustomize source.
- **Owned files changed:** `gitops/README.md`, `gitops/verify.sh`,
  `gitops/tools/{render-cluster-metadata.rb,render-edge-metadata.rb,assert-live-interface.rb}`,
  `gitops/interface-values/fixtures/{edge-prerequisites.json,edge-invalid-address.json}`,
  `gitops/interface-values/fixtures/expected/edge-metadata-phase-one.yaml`,
  `gitops/platform/edge-applications.yaml`,
  `gitops/environments/prod/edge/{kustomization.yaml,namespace.yaml,address-forwarding.yaml,certificate-proxy.yaml,reject-unknown-host.yaml,url-map.yaml}`,
  `gitops/environments/prod/edge/dns/{kustomization.yaml,namespace.yaml,dns-endpoint.yaml}`,
  `gitops/environments/prod/rings/ring-01/cells/cell-01/{cluster-reference.yaml,kcc-appset.yaml}`,
  and `gitops/environments/prod/rings/ring-01/cells/cell-01/kcc/{namespace.yaml,cloud-run-product-a.yaml,cohort-v3.yaml,cohort-v4.yaml}`.
  The former `gitops/environments/prod/edge/dns-endpoint.yaml` was removed
  when DNS became a separately gated application. This checkpoint is the only
  changed file outside `gitops/**`.
- **Completed work:** every cell `RunService`, regional serverless NEG,
  `ComputeBackendService`, and `IAMPolicyMember` now receives the exact project
  through ApplicationSet patches; both v3 and v4 backends are covered. Every
  production edge KCC kind receives the edge-owner Terraform project. The
  target proxy receives a protected full Certificate Manager map reference
  that `render-edge-metadata.rb` verifies belongs to that project. Workload
  metadata now carries the exact Terraform public DNS project, zone, and
  suffix. The DNS endpoint consumes those values and cannot instantiate until
  the validated address-ready label is true.
- **Two-phase contract:** phase one supplies only
  `certificate_map_ref`, renders edge metadata with `edge-owner=true` and
  `edge-address-ready=false`, and permits the infrastructure ApplicationSet.
  After authenticated Config Connector reconciliation, Pipeline reads
  `ComputeAddress/prod-products.status.address`, adds it as
  `load_balancer_ip`, reruns the renderer and live-interface gate, and merges
  the resulting metadata into the same bootstrap-owned Argo cluster Secret.
  The renderer rejects documentation, private, shared, loopback, link-local,
  multicast, and reserved IPv4 ranges. Only the resulting
  `edge-address-ready=true` label selects the DNS ApplicationSet. No automatic
  status replacement is claimed or implemented.
- **Interfaces consumed or produced:** consumed the accepted Terraform cell
  outputs `cluster_registration`, `cluster_interface`, and `dns_zones` without
  changing their contract. Produced the Pipeline-only protected input
  `{certificate_map_ref, load_balancer_ip?}` and the metadata annotations
  `edge-certificate-map-ref`, `edge-product-a-wildcard`, and optional
  `edge-load-balancer-ip`, plus labels `edge-owner` and
  `edge-address-ready`. Consumers are Pipeline bootstrap and the two production
  edge ApplicationSets.
- **Verification:** `bash gitops/verify.sh` passed the edge phase-one fixture,
  invalid documentation-address case, live annotation-source coverage, both
  cell backends, all edge KCC kinds, two-phase DNS selector, and rendered-source
  scans. Ruby parsed 154 non-template GitOps YAML files. `kustomize build`
  passed for all 49 Kustomizations. Karpenter chart `helm lint` and `helm
  template` passed. `bash helm/verify.sh` passed lint, schema, and rendering for
  customer201 and customer202.
- **Blockers:** none locally. The certificate-map existence check, KCC Ready
  condition, address status read, metadata merge, Argo generation, ExternalDNS
  record, certificate activation, and actual load-balancer routing require the
  gated authenticated environment. No cluster or GCP command was run.
- **Handoff:** Pipeline must perform the two phases exactly as documented in
  `gitops/README.md`, preserve the Argo Secret connection data while merging
  metadata, create `ConfigConnectorContext` for `kcc-edge-prod` on platform
  GKE, and never set `edge-address-ready=true` from an operator-provided or
  documentation address.

## Post-R1 GitHub federation fixture checkpoint — 2026-11-26

- **Status:** completed locally.
- **Owned files changed:**
  `gitops/interface-values/fixtures/platform.terraform-output.json`,
  `gitops/verify.sh`, and `docs/workstreams/gitops.md`.
- **Interface change consumed:** Terraform removed the repository-wide
  `github_repository_principal_set` string and now publishes
  `github_workload_identity_subjects`, keyed by `terraform-plan`,
  `packer-image-build`, `platform-bootstrap`, `ansible-nonproduction`, and
  `ansible-production`. Each fixture record now contains only its exact service
  account, protected environment, `refs/heads/main`, pinned workflow reference,
  and subject principal. No GitOps renderer consumes either trust output, so
  existing expected renderer fixtures did not change.
- **Verification:** `jq empty
  gitops/interface-values/fixtures/platform.terraform-output.json` passed;
  `bash gitops/verify.sh` passed, including the new five-purpose shape and
  renderer non-dependency assertion; direct smoke renders passed for
  `render-platform-cluster-metadata.rb`, `render-platform-interface.rb`, and
  `render-runner-interface.rb`.
- **Blockers:** none. This was a non-secret fixture/interface alignment and
  required no GCP or cluster access.
- **Handoff:** the GitOps fixture now matches the accepted purpose-scoped
  Terraform output. Pipeline and documentation remain the consumers of the
  actual authenticated GitHub-subject map; GitOps consumes none of its fields.

## Final direct-workflow claim fixture checkpoint — 2026-11-26

- **Status:** completed locally.
- **Owned files changed:**
  `gitops/interface-values/fixtures/platform.terraform-output.json`,
  `gitops/verify.sh`, and `docs/workstreams/gitops.md`.
- **Interface correction consumed:** each of the five
  `github_workload_identity_subjects` fixture records now has exactly
  `{identity, environment, workflow_ref, ref, subject, principal}`. The stale
  `job_workflow_ref` and `service_account_email` fields were removed. Purpose
  identities match Terraform: `terraform-plan`, `packer`, `bootstrap-runner`,
  and the shared `ansible` identity for its two separately approved
  environments.
- **Verification:** JSON parsing passed; `bash gitops/verify.sh` passed the
  exact key set, identity map, branch, direct-workflow reference, subject, and
  principal assertions; an explicit scan found neither `job_workflow_ref` nor
  `service_account_email` inside the GitHub subject map. Direct platform
  cluster, platform interface, and runner interface smoke renders passed and
  remain independent of the GitHub trust output.
- **Blockers:** none. No GCP or cluster access was used.
- **Handoff:** GitOps now matches Terraform's final direct-workflow output
  shape. No GitOps runtime manifest consumes this map.
