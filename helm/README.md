# Helm product charts

This directory implements the namespaced GKE product release boundary. One
Argo CD `Application` installs one `product-backend` release into the matching
customer namespace. The separate customer baseline owns that namespace,
`ResourceQuota`, and `LimitRange`; this product chart never creates namespaces,
cluster roles, Cloud Run services, load-balancer objects, or other cluster-wide
infrastructure.

## Charts

- `charts/platform-library` is a Helm library chart containing the standard
  naming and placement labels.
- `charts/product-backend` is a thin application chart containing a
  `Deployment`, `ServiceAccount`, `Service`, configuration `ConfigMap`, and
  optional HPA, PDB, `ServiceMonitor`, and Argo CD `PreSync` migration `Job`.

The application image is always rendered as `repository@sha256:digest`. The
schema rejects missing or malformed digests. Secret values are never accepted;
the chart accepts only names of pre-existing runtime and database Secrets. The
production secret sealing/external-secret lifecycle remains deferred.

All product pods select
`platform.example.com/capacity-class: application`, matching the GitOps-owned
Karpenter `NodePool`. The fixed GKE bootstrap pool is therefore not application
capacity.

## Value layering

Argo CD supplies files in this order, with later layers overriding earlier
ones:

```text
product -> environment -> ring -> cell -> customer-product
```

The placement fields `environment`, `ring`, `cell`, and `clusterId` come from
the accepted Terraform registration metadata through the GitOps declaration.
`customer` and `product` come from the customer-product declaration. Helm gets
no endpoint, kubeconfig, credential, or Terraform state value.

The complete machine-readable handoff is `helm/contract.yaml`. GitOps should
use:

```text
chart path:             helm/charts/product-backend
release name:           <customer>-<product>
destination namespace: placement.customer
value files:            product, environment, ring, cell, customer-product
workload Service name:  <customer>-<product>
workload Service DNS:   <customer>-<product>.<customer>.svc.cluster.local
```

The Argo release name is the canonical workload name. The Service, Deployment,
HPA, PDB, and default ServiceAccount are named exactly `<customer>-<product>`;
there is no fullname override. The chart fails rendering when the release name
or namespace differs from the placement values. Placement fields are strict
DNS labels and the workload name is explicitly capped at 63 characters.

## Synthetic customers

Both examples use Product A in production ring 1, cell 1, but pin independent
releases and configuration:

| Customer | Release | Immutable digest | Configuration |
|---|---|---|---|
| `customer201` | `4.2.0` | `sha256:aaaa...` | premium/cobalt, migration enabled |
| `customer202` | `4.1.3` | `sha256:bbbb...` | standard/graphite, ServiceMonitor enabled |

Run every local acceptance check with:

```sh
bash helm/verify.sh
```

The command builds the pinned local library dependency, runs `helm lint`
(including JSON Schema validation), and renders both customer releases. It
does not connect to Kubernetes or GCP.

## Migration compatibility

The optional migration job runs as an Argo CD `PreSync` hook using the same
immutable application image and database Secret reference as the workload. It
uses a pre-existing service account (the customer namespace `default` account
unless overridden) and deliberately does not depend on product resources that
are created during the later `Sync` phase.
Release authors must use expand/contract, backward-compatible migrations so
the previous application digest remains operable during rollback. Destructive
contract steps belong in a later release only after all consumers have moved.

## Deferred controls

Request authentication, workload mTLS/authorization, sidecar injection,
NetworkPolicy enforcement, and production secret sealing/external-secret
lifecycle are documented future hardening. This chart does not claim to
implement them.
