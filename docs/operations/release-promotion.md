# Independent release promotion and rollback

The repository uses immutable artifacts, a protected `main` branch, four production rings, and explicit customer cohorts. Percentage traffic splitting is not the customer-version mechanism.

## GKE backend promotion

1. Build and publish the application image once; record its immutable digest.
2. Test the chart/digest/configuration in a lower environment where that customer placement exists.
3. Update the customer-product values for the first production ring. The Argo Application remains one release per customer-product.
4. If needed, declare an expand/backward-compatible database migration as an Argo `PreSync` hook.
5. Merge. Argo reconciliation and the workflow health gate run automatically.
6. After ring-01 evidence is green, promote the same digest by reviewed PRs through ring-02, ring-03, and ring-04.

Customer201 and customer202 may stay on different digests and configuration versions in the same cell. A ring promotion can target one customer, a cohort, or all eligible releases without changing other customers.

## Cloud Run frontend promotion

1. Add a new immutable Cloud Run revision/tag to the cell/product service.
2. Merge the creation change. The workflow waits for Config Connector and verifies the resulting immutable revision/traffic state.
3. In a second PR, move selected customer hostnames from the old cohort host list to the new cohort host list in the environment URL map.
4. PR validation proves duplicate cohort membership is rejected; after merge, the workflow verifies Argo, Config Connector, and exact Cloud Run traffic before succeeding.
5. Promote to later rings with subsequent reviewed PRs.

The checked-in v3/v4 desired state assumes retained revision
`prod-r01-c01-product-a-v3-a1b1` already exists. A real rollout therefore uses
two sync-safe changes: create and verify the new immutable revision/tag, then
move host cohorts while retaining the previous tag for rollback. The combined
steady-state manifest must not be the first reconciliation of a new service.

The same external load-balancer IP and customer hostname remain stable. A cohort shares one load-balancer backend service and serverless NEG only when environment, cell, product, and revision tag are identical.

The backend request retains the customer host and uses `/product-a/api` from
Cloud Run through the private gateway. Istio then selects the exact Helm v2
Service `<customer>-<product>.<customer>.svc.cluster.local`. Local checks
cross-render that destination; live serverless NEG, load-balancer, private DNS,
internal LoadBalancer, and mesh behavior remain cloud-unverified.

## Rollback

- GKE: restore the previous chart version/application digest and configuration version in a PR. Merge automatically reconciles and verifies it.
- Cloud Run: move the affected hostname(s) back to the previous tagged-revision cohort in a PR. Merge automatically reconciles and verifies exact traffic.
- Database: application rollback assumes expand/contract migrations. Do not rely on an immediate schema rollback; destructive contract steps occur only after old consumers are gone.

Rollback is independently scoped to a customer-product where the data/schema contract permits it. Record the previous immutable digest/tag before promotion and do not delete it until the rollback window closes.

## Promotion gates

- Protected PR approval is the main gate; Argo sync waves only order dependencies.
- Use exactly the artifact tested in the previous ring.
- Do not rebuild an image during promotion.
- Require the automatic post-merge health gate and observability evidence before advancing.
- Pause by leaving later-ring declarations unchanged.
