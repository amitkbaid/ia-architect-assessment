# Accepted Helm to GitOps/Pipeline Contract

Status: contract v2 accepted by the coordinator on 2026-11-25 after independent review finding H3.

Consumers: GitOps and Pipeline workstreams.

The machine-readable source is `helm/contract.yaml`. The release boundary is one Argo CD Application and Helm release per customer-product:

```text
release name:          <customer>-<product>
destination namespace: placement.customer
chart:                 helm/charts/product-backend
library dependency:    helm/charts/platform-library version 0.1.1
```

Contract v2 makes the Argo release name the exact workload Service name. The
library and product chart versions are `0.1.1`, and consumers use this stable
service handoff:

```text
Service name: <customer>-<product>
namespace:    placement.customer
DNS:          <customer>-<product>.<customer>.svc.cluster.local
port:         service.port
```

The chart rejects a Helm release name that does not equal
`<placement.customer>-<placement.product>`. `fullnameOverride` is not part of
the contract. This prevents GitOps mesh routes from reconstructing a
chart-suffixed name that Helm does not publish.

GitOps applies values in this order, with later layers overriding earlier layers:

```text
product -> environment -> ring -> cell -> customer-product
```

Required non-secret placement values are `placement.environment`, `ring`, `cell`, `clusterId`, `customer`, and `product`. Immutable release values include the release version, image repository, and full `sha256` digest. The chart receives no Terraform state, cluster credential, endpoint, or secret value.

The chart schedules application workloads with:

```text
platform.example.com/capacity-class: application
```

which the GitOps-owned Karpenter NodePool must provide. Deferred request authentication, mTLS/authz, sidecar injection, NetworkPolicy enforcement, and secret lifecycle are not chart claims.

The offline acceptance command is:

```bash
bash helm/verify.sh
```

It builds the pinned local dependency, lints/schema-validates the chart, renders customer201 and customer202 with exact Service names plus distinct immutable digests/configuration, and verifies that an incorrect release name, unknown root values, and mutable digest values fail validation.
