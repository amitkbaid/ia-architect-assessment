# Accepted Image Factory Contract

Status: runtime contract v2 accepted by the coordinator on 2026-11-25 after independent review findings H1/H5/H8.

Consumers: Packer, Ansible, Terraform, and pipeline workstreams.

## Build-time ownership

Packer invokes:

```text
ansible/playbooks/image-build.yml
```

against its ephemeral GCE builder host. The playbook owns these build-only roles:

- `base_hardening`
- `postgresql_packages`
- `image_agents`

Accepted non-secret build inputs include:

- `postgresql_major_version` (default example: `16`)
- PostgreSQL repository/key/package selection
- `postgresql_template_dir` (default `/etc/platform/postgresql`)
- `platform_service_user` (default `postgres`)
- `content_version`

The build installs packages, hardening, guest/observability agents, directories, and configuration templates. It must not initialize a PostgreSQL data directory or accept runtime secrets, primary/replica role, customer database, or customer data inputs.

The image contains this machine-readable marker:

```text
/etc/platform/image-build.json
```

with at least `postgresql_major` and `content_version`. Runtime Ansible asserts the marker before configuration.

## Runtime Ansible boundary

The shared runner invokes `ansible/playbooks/runtime-configure.yml` using GCP dynamic inventory filtered by stable labels:

- `environment`
- `component=postgresql`
- `db_cluster`

The inventory hostname is the GCE instance name and is composed into
`postgresql_node_id` for per-node selection.

Runtime configuration owns data-disk initialization/mounting, PostgreSQL configuration, initial topology, physical asynchronous streaming replication, customer databases/roles, maintenance ordering, and pipeline-orchestrated controlled failover/reseed. Secret values are injected only at job runtime and are never stored in inventory or Git.

Terraform device name `postgres-data` maps exactly to runtime path
`/dev/disk/by-id/google-postgres-data`. The database root publishes a
non-secret `runtime_interface` containing:

```text
data_device_name
data_device_path
postgresql_replication_cidrs
postgresql_client_cidrs
postgresql_runner_ssh_cidrs
postgresql_target_tag
postgresql_primary_dns_project_id
postgresql_primary_dns_managed_zone
postgresql_primary_dns_name
update_policy_type
replacement_method
node_id_source
target_size
```

`postgresql_replication_cidrs` and `postgresql_client_cidrs` are distinct,
non-empty lists. Runtime automation fails closed rather than falling back to a
repository-wide CIDR. The primary DNS name is absolute and belongs to the
Terraform-owned private zone.

`postgresql_node_id` is the unique GCE instance name returned by dynamic inventory, not a common instance-template label. The MIG uses `RECREATE` and an `OPPORTUNISTIC` update policy, so Terraform does not proactively replace a role-unknown primary. The protected merge workflow discovers exact roles, replaces the replica first, supplies the verified target name for the controlled failover, then replaces/reseeds the former primary. The shared runner supplies one exact discovered instance name as `postgresql_primary_node_id` for initial topology and each bounded runtime operation. Steady-state role discovery uses `SELECT pg_is_in_recovery()`; no mutable primary/replica infrastructure label is allowed.

The protected runner owns these post-boot actions; none provisions infrastructure:

- `post-mig-change`: configure and verify the two-member topology after initial creation or an explicit replacement, then confirmation-gate the primary DNS update.
- `failover`: fence and promote the exact target, verify its role, then update the stable primary DNS record.
- `endpoint-update`: strict recovery operation for the DNS step after an irreversible promotion.
- `reseed`: confirmation-gated rejoin of the fenced former primary as a replica.

DNS mutation requires only record-set list/create/update/delete and DNS change
create/get permissions in the selected private zone. Confirmation strings bind
the operation to the database cluster and exact managed-instance name.

## Packer manifest handoff

The Packer manifest `custom_data` contract is:

```json
{
  "schema_version": "1",
  "image_self_link": "projects/<image-project>/global/images/<immutable-image-name>",
  "image_name": "<immutable-image-name>",
  "image_project_id": "<image-project>",
  "build_id": "<build-id>",
  "source_commit": "<source-commit>",
  "postgresql_major": "16",
  "content_version": "<content-version>"
}
```

The pipeline may calculate a SHA-256 checksum after the manifest is closed. A manifest must not claim a checksum of itself.

## Terraform consumption

The database root input is:

```hcl
postgres_image_self_link = "projects/<image-project>/global/images/<immutable-image-name>"
```

The `postgresql_stateful_mig` module receives `image_self_link` explicitly. It accepts the canonical relative self-link above or the equivalent full Compute API self-link. Moving image families are rejected for the production contract.

Terraform consumes only `custom_data.image_self_link`. It does not consume Packer builder `artifact_id`, discover the latest family member, or read Packer files from inside a reusable module.
