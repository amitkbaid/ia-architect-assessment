# Shared Ansible runner contract

The platform GKE cluster hosts distinct ephemeral runner pools for production
and non-production Ansible jobs. Each pool has its own Kubernetes service
account, Workload Identity principal, namespace, network policy, labels, and
concurrency limit. A job receives short-lived Google credentials; service
account key files are forbidden.

## Inventory contract

The runner sets `GCP_PROJECT_ID`, `GCP_ENVIRONMENT`, and `GCP_DB_CLUSTER`, then
uses `inventories/gcp_compute.yml`. The inventory filters running instances by
the stable `environment`, `component=postgresql`, and `db_cluster` labels and
composes private `ansible_host` addresses. Jobs also retain the environment and
database-cluster limit as a defensive check:

```bash
export ANSIBLE_CONFIG=ansible/ansible.cfg
export GCP_PROJECT_ID=example-prod-service-project
export GCP_ENVIRONMENT=prod
export GCP_DB_CLUSTER=prod-main
ansible-inventory -i ansible/inventories/gcp_compute.yml --graph
ansible-playbook -i ansible/inventories/gcp_compute.yml \
  ansible/playbooks/post-mig-change.yml \
  --limit 'env_prod:&db_cluster_prod_main' \
  --extra-vars '{
    "postgresql_primary_node_id":"prod-main-db-x7f3",
    "postgresql_replication_cidrs":["10.10.64.0/20"],
    "postgresql_client_cidrs":["10.24.0.0/16"],
    "postgresql_primary_dns_project_id":"acme-prod-example",
    "postgresql_primary_dns_managed_zone":"prod-db-private",
    "postgresql_primary_dns_name":"postgres-primary.prod.internal.example.com.",
    "postgresql_primary_endpoint_confirmation":"UPDATE-ENDPOINT:prod-main:prod-main-db-x7f3"
  }'
```

The stable discovery labels are `environment`, `component=postgresql`,
and `db_cluster`. `postgresql_node_id` is composed from the exact unique GCE
managed-instance name returned by inventory; it is not read from a shared
instance-template label. The initial-primary input must be one of the exact two
discovered names. There is deliberately no mutable primary label. Steady-state
automation discovers roles with `SELECT pg_is_in_recovery()`.

## Terraform-to-Ansible runtime inputs

The protected runner obtains these non-secret fields from the approved
Terraform database/network outputs for the selected environment; operators do
not copy them into a reusable inventory file:

| Variable | Contract |
|---|---|
| `postgresql_data_device` | Exact `/dev/disk/by-id/google-postgres-data`, derived from Terraform `device_name = "postgres-data"` |
| `postgresql_replication_cidrs` | Non-empty list of primary-subnet CIDRs containing the two MIG members |
| `postgresql_client_cidrs` | Non-empty, separate list of GKE pod CIDRs allowed to connect on TCP/5432 |
| `postgresql_primary_dns_project_id` | Project containing the private Cloud DNS zone |
| `postgresql_primary_dns_managed_zone` | Managed-zone resource name, not a DNS suffix |
| `postgresql_primary_dns_name` | Absolute stable writer FQDN ending in `.` |

The runtime playbook fails before disk initialization when either CIDR list is
empty, duplicated, overlapping, non-canonical, non-IPv4, or contains
`0.0.0.0/0`. The replication list renders only physical-replication rules;
the client list renders application database rules. The synthetic production
example uses `10.10.64.0/20` and `10.24.0.0/16`, matching the checked-in Shared
VPC production primary-subnet and pod ranges.

SSH is allowed only over Shared VPC private addresses. The runner trusts a
job-scoped `known_hosts` artifact produced from the expected MIG instances;
host-key checking stays enabled. The runner network identity may reach TCP/22
on database instances and the database subnet; general CI runners may not.

## Secret injection

The runner maps protected secret-store values to job-scoped environment
variables. Inventory, extra-var files, logs, and Git contain only environment
variable names. The playbooks use `no_log` around secret-consuming tasks.

Initial replication requires:

```text
POSTGRES_REPLICATION_PASSWORD
```

Customer onboarding supplies an allow-listed variable for each database:

```yaml
postgresql_customer_databases:
  - customer_id: customer201
    database: customer201
    owner: customer201_owner
    password_env: CUSTOMER201_DB_PASSWORD
    schemas: [product_a]
```

The protected runner exports `CUSTOMER201_DB_PASSWORD`; the value above is not
part of the repository. Invoke the playbook only against the intended cluster:

```bash
ansible-playbook -i ansible/inventories/gcp_compute.yml \
  ansible/playbooks/customer-databases.yml \
  --limit 'env_prod:&db_cluster_prod_main' \
  --extra-vars @/runner/input/customer201.yml
```

The extra-vars file is an ephemeral runner input and must contain identifiers
and environment-variable names only.

## Maintenance and failover triggers

Routine configuration maintenance is ordered replica-first, primary-last:

```bash
ansible-playbook -i ansible/inventories/gcp_compute.yml \
  ansible/playbooks/maintenance.yml \
  --limit 'env_prod:&db_cluster_prod_main' \
  --extra-vars postgresql_maintenance_action=reload
```

Manual failover requires a protected production environment, approval, an
exact target, a confirmation bound to both the cluster and that target, and
stable private-DNS inputs:

```bash
ansible-playbook -i ansible/inventories/gcp_compute.yml \
  ansible/playbooks/manual-failover.yml \
  --limit 'env_prod:&db_cluster_prod_main,localhost' \
  --extra-vars '{
    "failover_target_node_id":"prod-main-db-p9k2",
    "failover_confirmation":"PROMOTE:prod-main:prod-main-db-p9k2",
    "postgresql_primary_dns_project_id":"acme-prod-example",
    "postgresql_primary_dns_managed_zone":"prod-db-private",
    "postgresql_primary_dns_name":"postgres-primary.prod.internal.example.com."
  }'
```

The playbook validates the zone before it stops anything, stops and fences the
former primary, promotes and verifies the replica, then creates or updates the
stable A record to the promoted node's private IP and reads it back. The runner
identity needs only the selected zone's record-set get/list/create/update/delete
permissions; a zone-scoped custom role is preferred over project-wide DNS
administration. This remains a manual non-HA workflow.

If the database promotion succeeds but DNS mutation or read-back fails, do not
point clients back to the fenced former primary. Repair the runner permission or
zone input, discover the live primary again, and invoke:

```bash
ansible-playbook -i ansible/inventories/gcp_compute.yml \
  ansible/playbooks/update-primary-endpoint.yml \
  --limit 'env_prod:&db_cluster_prod_main' \
  --extra-vars '{
    "postgresql_primary_dns_project_id":"acme-prod-example",
    "postgresql_primary_dns_managed_zone":"prod-db-private",
    "postgresql_primary_dns_name":"postgres-primary.prod.internal.example.com.",
    "postgresql_primary_endpoint_confirmation":"UPDATE-ENDPOINT:prod-main:prod-main-db-p9k2"
  }'
```

After endpoint recovery, re-clone the fenced former primary from the discovered
writer. A failed reseed restores the fence and leaves the target stopped:

```bash
ansible-playbook -i ansible/inventories/gcp_compute.yml \
  ansible/playbooks/reseed-rejoin.yml \
  --limit 'env_prod:&db_cluster_prod_main,localhost' \
  --extra-vars '{
    "reseed_target_node_id":"prod-main-db-x7f3",
    "reseed_confirmation":"RESEED:prod-main:prod-main-db-x7f3"
  }'
```

## MIG lifecycle linkage

1. Packer invokes `playbooks/image-build.yml` and publishes the immutable image
   self-link in its manifest.
2. Terraform consumes that exact self-link in the MIG instance template and
   preserves each stateful data disk across instance recreation.
3. After Terraform creates the MIG or an operator explicitly replaces one
   instance, the infrastructure job must invoke the protected shared runner and
   wait for `post-mig-change.yml` to finish. Terraform does not execute
   Ansible and Ansible does not create or replace infrastructure.
4. The trigger passes the exact currently writable managed-instance name plus
   the Terraform-published replication/client CIDR lists. It gates completion
   on exact two-node discovery, disk mount, image-marker validation,
   `pg_is_in_recovery()` role discovery, and replication configuration.
5. On first creation, the protected endpoint-update operation creates the
   stable writer A record. After manual failover the failover playbook updates
   that record itself. Application configuration always uses the stable FQDN,
   never a managed-instance address.
6. Customer onboarding invokes `customer-databases.yml`; ordinary application
   releases do not mutate the database host.
7. Image upgrades replace the replica instance first, invoke and validate the
   protected runtime trigger, then perform a confirmed failover before replacing
   the former primary. The Terraform MIG update policy remains opportunistic;
   unattended role-unaware replacement is forbidden.
8. Only after the endpoint points at the promoted writer and the former primary
   has been reseeded/rejoined may the next operator-controlled replacement run.
   The actual GCP replacement remains a gated infrastructure operation, not an
   Ansible provisioning action.
