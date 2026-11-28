# GitOps deployment model

This tree is the desired state for the central Argo CD instance in the platform
GKE cluster. The bootstrap pipeline installs Argo CD and one Config Connector
operator on that central cluster, registers workload clusters with short-lived
credentials, and applies `bootstrap/root-application.yaml`. It also creates a
namespaced `ConfigConnectorContext` on the platform cluster for each cell KCC
namespace (for example `kcc-prod-r01-c01`). Config Connector is not installed on
workload clusters, and Terraform does not store Argo cluster Secrets.

## Hierarchy and branch model

The single protected `main` branch carries environment and ring overlays:

```text
root Application
  -> environment Application
    -> ring Application
      -> cell Application
        -> cluster Application (selected by registered-cluster labels)
          -> customer baseline Application
            -> customer/product Helm Application
```

The repository starts with one dev cell, one stage cell, two UAT cells, and four
production rings with two cells each. A cell's `clusters/` directory precedes
its `customers/` declarations and can gain additional cluster directories
without changing the higher-level hierarchy. Lower-environment customer
placements are on demand.

Registered Argo CD cluster Secrets are created by the bootstrap pipeline and
must carry these labels:

```yaml
platform.example.com/environment: prod
platform.example.com/ring: ring-01
platform.example.com/cell: cell-01
platform.example.com/cluster-id: prod-r01-c01-gke-01
platform.example.com/role: workload
```

The files named `cluster-reference.yaml` are non-secret audit records of the
accepted Terraform `cluster_registration` handoff. They do not register a
cluster and deliberately contain no API endpoint, CA data, token, or kubeconfig.
They are excluded from every live Kustomization.

## Ownership

- Cell applications own cell-specific Cloud Run services, tagged revision
  cohorts, serverless NEGs, and backend services through Config Connector.
- One production edge infrastructure application owns the global address,
  forwarding rule, target proxy, URL map, rejection backend, and host cohorts.
  A separate DNS application appears only after the address is ready. This
  prevents multiple cell applications from editing the URL map or publishing a
  placeholder address.
- Every Config Connector object receives its exact project from the selected
  edge-owner cluster Secret. Terraform owns the project, network, and cluster
  foundations; the protected deployment input supplies a full reference to a
  pre-existing GCP-managed Certificate Manager map in that same project.
- ExternalDNS in the platform cluster owns public wildcard records. A
  service-source ExternalDNS instance in each workload cluster owns only that
  cluster's private gateway record; project, managed-zone name, suffix, and GSA
  come from Terraform outputs. Both instances filter by project, visibility,
  zone ID, and suffix. No service-account key is stored here.
- Workload-cluster applications own Karpenter node classes/pools and product
  Helm releases. The fixed GKE bootstrap pool is tainted for the Karpenter
  controller and essential system components; deployed services select
  Karpenter-managed nodes.
- `platform` and `workloads` AppProjects separate controller/edge authority
  from customer product and mesh-route authority. The platform project remains
  intentionally administrative, but its destinations are restricted to the
  platform namespaces rather than every namespace on every cluster.

## Terraform values consumed exactly

Cloud Run Direct VPC egress consumes the fully qualified values from
`direct_vpc_egress.network` and `direct_vpc_egress.subnetwork`. Its runtime
identity comes from `cloud_run_runtime_service_account_email`; DNS values come
from `dns_zones`, and Config Connector identity values come from
`gitops_identity_interface`. The checked-in files under `interface-values/`
are synthetic Terraform-output fixtures, not copied state.

The authenticated pipeline captures non-secret `terraform output -json` and
renders metadata records for the platform and workload Argo cluster Secrets:

```sh
ruby gitops/tools/render-platform-cluster-metadata.rb \
  PLATFORM_GKE_OUTPUT.json PLATFORM_FOUNDATION_OUTPUT.json \
  > PLATFORM_METADATA.yaml
ruby gitops/tools/render-cluster-metadata.rb CELL_OUTPUT.json \
  > WORKLOAD_METADATA.yaml
ruby gitops/tools/assert-live-interface.rb \
  PLATFORM_METADATA.yaml WORKLOAD_METADATA.yaml
```

The bootstrap path merges only the rendered labels and annotations into the
corresponding Argo cluster Secrets; it does not apply the ConfigMap-shaped
transport records as Kubernetes resources. Root-tracked ApplicationSets read
those live Secret annotations to inject project, region, Cloud Run GSA, exact
VPC self-links, DNS project/zone/suffix, and controller/runner GSAs. This avoids
a self-heal conflict between generated overlays and Git-tracked configuration.
The gate rejects missing fields, non-self-link network values, and documentation
placeholders. Reusable Terraform modules do not read state, and GitOps never
reconstructs email addresses or self-links.

`render-cell-interface.rb`, `render-platform-interface.rb`, and
`render-runner-interface.rb` exist only to test checked-in synthetic fixtures.
Their output is never used by the authenticated deployment path. Everything
under `interface-values/fixtures/` is excluded from live Kustomizations.

Karpenter additionally needs the dedicated node service-account email and pod
range names. These are marked as Terraform interface inputs in the workload
overlay; no default Compute Engine service account is assumed.

The production edge uses an explicit two-phase contract. First, the protected
pipeline input contains the complete Certificate Manager reference but no
address:

```json
{"certificate_map_ref":"projects/REAL_PROJECT/locations/global/certificateMaps/prod-products-managed"}
```

The pipeline renders and merges the edge-owner metadata, passes the live gate,
and permits only the infrastructure ApplicationSet to sync:

```sh
ruby gitops/tools/render-edge-metadata.rb \
  WORKLOAD_METADATA.yaml EDGE_INPUT.json > EDGE_METADATA.yaml
ruby gitops/tools/assert-live-interface.rb EDGE_METADATA.yaml
```

`render-edge-metadata.rb` requires the certificate map to be in the exact
Terraform project and copies the Terraform public-zone project, name, and
suffix into the edge metadata. After Config Connector reports
`ComputeAddress/prod-products.status.address`, the authenticated pipeline adds
that exact address to `EDGE_INPUT.json`, reruns the renderer, merges the new
metadata, and reruns the gate. The renderer rejects documentation, private,
shared, loopback, link-local, multicast, and reserved IPv4 ranges. Only then
does it set `edge-address-ready=true`, causing the DNS ApplicationSet to exist.
There is no checked-in fallback address and no claim of automatic status
replacement. Private key material is never stored in this repository.

The bootstrap cluster-registration step copies only non-secret Terraform
outputs into Argo cluster-Secret labels/annotations: placement tuple, project,
region, Karpenter controller/node GSAs, network/subnet, pod range, ExternalDNS
GSA, private-zone identifiers, private gateway FQDN, and Config Connector
identity. The Karpenter controller KSA is always
`karpenter-system/karpenter`; public and private ExternalDNS use the exact KSA
`external-dns/external-dns`; their GSA bindings in the platform and every
workload identity pool are Terraform-owned.

## Mesh and private gateway DNS

Every workload cluster receives pinned Istio `base`, `istiod`, and `gateway`
charts at version `1.32.0`. Istiod and the `cell-gateway` workload select
Karpenter-managed application capacity. The gateway chart creates the internal
LoadBalancer Service and pods with selector `asm-ingress: cell-gateway`; the
GitOps `Gateway` uses the same selector. The Service annotation is reconciled
into the Terraform-owned private Cloud DNS zone by that cluster's ExternalDNS.

The Cloud Run frontend calls the generated private gateway FQDN and preserves
the original customer host while using `/product-a/api`. VirtualServices match
that customer host and path, then route to the Helm v2 contract DNS name
`<customer>-<product>.<customer>.svc.cluster.local`. Application workload
sidecar injection, request authentication, mTLS, and authorization policy
remain deferred; gateway injection is part of the gateway chart itself.

## Isolated shared runners

The central platform cluster installs pinned Actions Runner Controller chart
`0.23.7`. Terraform/bootstrap, VPC-connected Packer, Ansible non-production,
Ansible production, and general CI runners use separate namespaces, exact
workflow labels, distinct KSAs, ResourceQuotas, and bounded replicas. All
runner and controller pods use Karpenter application capacity. Packer labels
are exactly `[self-hosted, linux, packer, vpc-connected]`; Ansible pools match
the workflow's `production`/`nonproduction` label.

The controller references protected Secret `runner-system/arc-github-app` but
does not create or contain it. Production secret sealing/external-secret
lifecycle remains deferred, so bootstrap must materialize that protected
reference before runner reconciliation.

## Promotion and rollback

Product metadata pins immutable image digests and configuration versions. A
release PR first adds a tagged Cloud Run revision and/or new Helm digest to the
lowest ring. A later PR moves selected customer hostnames between cohort lists
or updates an individual customer product declaration. Rollback restores the
previous tag/digest; no percentage-based split determines customer versions.

The example desired state retains `prod-r01-c01-product-a-v3-a1b1` while
promoting `v4`. That v3 revision must already exist in the target Cloud Run
service before this combined steady-state manifest is reconciled. A real
promotion therefore lands in two sync-safe changes: create the new immutable
revision and tag first, then move host cohorts and retain the previous tag for
rollback. Config Connector admission/reconciliation of that transition is an
authenticated-environment check.

Production order is `ring-01` through `ring-04`. Sync waves order prerequisites
within an application, while protected PR approval remains the promotion gate.

## Deferred controls

This assignment does not claim to implement Cloud Armor, request
authentication, workload mTLS/authorization policy, sidecar injection,
NetworkPolicy enforcement, or a production secret sealing/external-secret
lifecycle. The manifests retain scheduling, quotas, concurrency, and maximum
instance controls that address noisy-neighbour risk. The deferred controls are
security hardening, not substitutes for resource isolation.

## Offline verification

Run from the repository root:

```sh
bash gitops/verify.sh
kustomize build gitops/environments
kustomize build gitops/platform
kustomize build gitops/platform/runners
kustomize build gitops/catalog/workload/karpenter
```

`gitops/verify.sh` includes negative fixtures for duplicate customer placement,
invalid cluster tuple, cell capacity above 25 customers, and duplicate host
cohorts. It also cross-renders both Helm v2 customer Services, validates mesh
destinations, compares the Terraform bootstrap taint with the Karpenter
toleration, verifies runner labels and exact ExternalDNS KSAs, proves that
synthetic interface records are absent from live Kustomizations, and checks
every synthetic output renderer against its committed fixture output. It also
rejects documentation addresses, verifies every cell and edge backend receives
the live project patch, proves the DNS ApplicationSet is address-gated, and
scans the rendered Cloud Run/edge sources for example projects and the former
documentation IP.

These commands parse and render desired state only. They do not contact Argo
CD, a Kubernetes cluster, or GCP. CRD admission and cloud reconciliation remain
authenticated-environment checks.
