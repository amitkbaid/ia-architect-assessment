# PostgreSQL image and runtime lifecycle

## Immutable image path

1. The protected Packer job starts a private temporary GCE builder with no external IP.
2. Packer invokes only `ansible/playbooks/image-build.yml`.
3. Build-time roles install hardening, PostgreSQL packages, agents, templates, and `/etc/platform/image-build.json`.
4. Packer publishes `platform-postgresql-<major>-<content-version>` and a manifest containing `custom_data.image_self_link`.
5. The pipeline extracts that exact image reference. Terraform never selects a moving image family.
6. The environment database root passes it as `postgres_image_self_link` to the stateful MIG module.

The image contains no PostgreSQL data directory, runtime secret, primary/replica assignment, customer database, or customer data.

## Post-boot configuration

After Terraform creates/replaces MIG instances, the protected environment-specific Ansible runner:

1. Sets `GCP_PROJECT_ID`, `GCP_ENVIRONMENT`, and `GCP_DB_CLUSTER`, then discovers both private instances through the stable `environment`, `component=postgresql`, and `db_cluster` labels.
2. Confirms the baked image marker.
3. Initializes and mounts the `postgres-data` stateful disk.
4. Uses each exact unique GCE managed-instance name as `postgresql_node_id` and selects one discovered name as the one-time initial primary.
5. Configures one primary and one physical asynchronous replica.
6. Uses `pg_is_in_recovery()` for all steady-state role discovery and points the stable private writer DNS record at the verified primary.

The stateful MIG has target size two, stateful disk delete rule `NEVER`, update
type `OPPORTUNISTIC`, replacement method `RECREATE`, and proactive instance
redistribution disabled. Terraform therefore does not attempt to infer or
replace a current database role. The protected merge workflow invokes
`post-mig-change` after initial creation or its controlled
replacement, supplying the exact selected primary instance and confirmation
`UPDATE-ENDPOINT:<db-cluster>:<instance-name>`.

Customer onboarding later invokes `customer-databases.yml`; ordinary application releases do not reconfigure the database host.

## Maintenance

Reload or restart replicas before the current primary:

```bash
ansible-playbook -i ansible/inventories/gcp_compute.yml \
  ansible/playbooks/maintenance.yml \
  --limit 'env_prod:&db_cluster_prod_postgresql' \
  --extra-vars postgresql_maintenance_action=reload
```

Minor image/package maintenance is replica first, validate replication, then scheduled primary maintenance. Major-version upgrades require a separately approved `pg_upgrade` or dump/restore plan and are not automated here.

## Protected automatic lifecycle operations

The `database-runtime` job in `.github/workflows/platform-rollout.yml` calls
`scripts/pipeline/shared-ansible-runner.sh` from the separately labelled
production or non-production runner pool. The wrapper validates the database
root's `runtime_interface`, including distinct replication/client CIDRs, the
exact `/dev/disk/by-id/google-postgres-data` path, private-DNS fields, and MIG
lifecycle settings, before selecting a playbook.

Its bounded operations are:

| Operation | Purpose | Exact confirmation |
|---|---|---|
| `post-mig-change` | Configure/reconcile the two members after creation or controlled replacement and set the writer endpoint | `UPDATE-ENDPOINT:<cluster>:<instance>` |
| `failover` | Fence the former primary, promote the exact target, verify it, and change writer DNS; production-only in the wrapper | `PROMOTE:<cluster>:<target-instance>` |
| `endpoint-update` | Repair the stable DNS step after a verified irreversible role change | `UPDATE-ENDPOINT:<cluster>:<instance>` |
| `reseed` | Rebuild the exact fenced former primary from the surviving writer and rejoin it as a replica | `RESEED:<cluster>:<instance>` |
| `customer-onboard` | Create one validated customer database, owner, and schema set on the discovered writer | `ONBOARD:<cluster>:<customer>` |

This is not an automatic-HA design: there is no health-triggered primary
election. During an approved image/database rollout, however, the pipeline
discovers exact roles with `pg_is_in_recovery()`, recreates the replica,
promotes it, recreates/reseeds the former primary, and verifies that both MIG
members use the intended template. The exact confirmation is generated from
the discovered target. The underlying playbook invocation is:

```bash
ansible-playbook -i ansible/inventories/gcp_compute.yml \
  ansible/playbooks/manual-failover.yml \
  --limit 'env_prod:&db_cluster_prod_postgresql,localhost' \
  --extra-vars 'failover_target_node_id=prod-postgresql-x7f3 failover_confirmation=PROMOTE:prod-postgresql:prod-postgresql-x7f3'
```

The playbook stops and fences the former primary, promotes the selected replica,
verifies it is writable, and updates the stable private writer record. If the
DNS step fails after promotion, use only `endpoint-update`; do not repeat the
promotion. The former primary stays fenced until `reseed` has rebuilt and
verified it as a replica.

The workflow, inventory discovery, DNS update, replication, controlled
failover, and reseed are checked-in automation. They were not executed against
GCP during this implementation.

## Backup appendix

Backups are not part of the requested initial implementation. Recommended future controls are scheduled Persistent Disk snapshots with retention/restore testing and optional customer-scoped `pg_dump` to protected GCS. A snapshot alone is not evidence of a recoverable database; periodic restore tests and documented RPO/RTO are required.
