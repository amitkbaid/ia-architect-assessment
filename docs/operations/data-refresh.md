# Production-to-UAT data refresh

Production-to-UAT is the only approved production-data sharing flow. It applies to the same customer only. Each environment retains an independent PostgreSQL cluster; there is no live cross-environment connection or replication.

## Controlled flow

```text
prod/customer201 database
  -> consistent pg_dump
  -> mandatory masking/transformation
  -> encrypted, short-lived GCS artifact
  -> restore into uat/customer201 database
  -> validation
  -> artifact expiry/deletion
```

## Git-declared procedure

1. Obtain customer/data-owner approval before PR approval.
2. Add customer-specific masking and assertion SQL below `automation/masking/`.
3. Add a strict request below `automation/requests/data-refresh/`, using the synthetic example as the schema. It must name `prod` as source, `uat` as target, the same customer database, protected secret names, cluster/application identifiers, and a customer-scoped GCS prefix.
4. Open the PR. Credential-free checks validate the schema and reject extra keys, non-prod-to-UAT flows, paths outside the masking directory, or a non-customer-scoped transfer URI.
5. Merge. The `data-refresh` job first binds projects, primary DNS names, UAT cluster, and applications to protected Terraform/GitOps interfaces. Because the database is shared by all of that customer's products, it derives and pauses every product application for the customer through central Argo. It dumps only that customer, masks and asserts inside the pinned PostgreSQL container, uploads the masked dump, restores to UAT, reenables and verifies every product application, and writes a request-digest-bound protected completion marker.
6. The final rollout gate succeeds only after the integrated GitOps/runtime verification passes. A retry sees the completion marker and does not repeat a completed refresh.

Request files are immutable execution records. Added or modified requests are
executed. Deleting one is ignored and does not reverse a completed operation.
A changed request must use a new `request_id`; reusing an existing ID with
different content fails closed.

## Prohibited flows

- Production data to dev or stage.
- Customer A data restored into Customer B.
- Direct UAT access to the production database.
- Continuous cross-environment replication.
- Unmasked production artifact in a general CI artifact store or repository.

Dev and stage use synthetic or independently generated data.

## Implementation status

The automatic request validator and execution path are implemented in
`scripts/pipeline/validate-operation-request.rb` and
`scripts/pipeline/execute-data-refresh.sh`. They are locally syntax/schema
validated but have not been run against GCP, a production database, or a real
Argo installation. Transfer-bucket lifecycle and identity grants are external
prerequisites. Backup/snapshot automation remains outside the initial scope.
