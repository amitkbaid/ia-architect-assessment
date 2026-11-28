# Ansible checkpoint

Owner: `/root/ansible_agent`

- Completed work: image-build and runtime database automation completed; accepted image handoff delivered.
- Files changed: `ansible/**`.
- Checks/results: 28 YAML files parsed; representative image marker parsed as JSON; boundary scan passed. Native Ansible tools unavailable.
- Blockers: local `ansible-playbook` and `ansible-lint` are unavailable; GCP runtime checks require the protected runner.
- Next action: no implementation action; preserve for integration checks.

## 2026-11-24 identity-contract repair

- Resumed after the accepted image contract changed the runtime node identity
  from a shared `node_id` label to the exact unique GCE managed-instance name.
- Reviewed `AGENTS.md`, the implementation plan, this checkpoint, and the
  amended image contract before editing.
- Next action: update only Ansible inventory, runtime selection validation,
  synthetic examples, and runner documentation; then rerun local checks.

### Completion

- Completed: dynamic inventory now filters by `environment`, `component`, and
  `db_cluster`, and composes `postgresql_node_id` from the unique GCE instance
  `name`. Runtime initialization and manual failover require an exact selected
  instance name, exactly two unique hosts, and exactly one primary/replica.
- Files changed: `ansible/inventories/gcp_compute.yml`,
  `ansible/inventories/group_vars/all.yml`,
  `ansible/inventories/synthetic/hosts.yml`,
  `ansible/playbooks/runtime-configure.yml`,
  `ansible/playbooks/manual-failover.yml`, and
  `ansible/runbooks/shared-runner.md`.
- Checks/results: all 28 Ansible YAML files parsed; image-marker JSON shape
  parsed; synthetic two-host exact-name/primary-membership check passed; legacy
  `labels.node_id` and `node-0N` scan passed. Secret-pattern matches were only
  environment lookups and rotation booleans, not stored values.
- Blockers: `ansible-playbook` and `ansible-lint` remain unavailable locally;
  no GCP inventory or runtime operation was attempted.
- Next action: coordinator/pipeline can consume the repaired inventory and
  exact managed-instance-name runner contract.

## 2026-11-25 independent-review repairs H1/H5/H8

- Resumed after coordinator acceptance of the PostgreSQL disk, network-policy,
  and non-HA lifecycle findings. Reviewed the independent report, image
  contract, Terraform/Pipeline checkpoints, current Terraform database/device
  implementation, and the existing Ansible runtime paths.
- Scope: align the GCE by-id path, split and validate replication/client CIDR
  contracts, implement explicit reseed/rejoin and stable-primary DNS update
  operations, and document the protected post-MIG-change trigger.
- Next action: implement only `ansible/**`, publish proposed Terraform/Pipeline
  handoff fields to the coordinator, and run local non-cloud checks.

### Completion

- Completed H1: the runtime device is now exactly
  `/dev/disk/by-id/google-postgres-data`, matching Terraform device
  `postgres-data`. `ansible/tests/verify_contracts.rb` asserts the Terraform
  template/MIG output and every Ansible default/example remain aligned.
- Completed H5: replaced the shared CIDR with required, distinct
  `postgresql_replication_cidrs` and `postgresql_client_cidrs` lists. Runtime
  configuration fails before disk work for absent, duplicate, overlapping,
  invalid, non-canonical, IPv6, or default-route inputs. `pg_hba.conf` renders
  replication and application rules separately. Synthetic production values
  match the checked-in production primary subnet and pod range.
- Completed H8: added protected `post-mig-change.yml`, confirmation-gated
  Cloud DNS writer reconciliation, fenced-node `reseed-rejoin.yml`, and
  standalone endpoint recovery. Failover preflights the private zone/record
  read path, promotes and verifies before DNS mutation, and retains explicit
  non-HA semantics. Failed reseed restores the fence and stops the target.
- Files changed: `ansible/ansible.cfg`, `ansible/README.md`,
  `ansible/filter_plugins/platform_network.py`,
  `ansible/inventories/group_vars/all.yml`,
  `ansible/inventories/synthetic/hosts.yml`,
  `ansible/playbooks/runtime-configure.yml`,
  `ansible/playbooks/manual-failover.yml`,
  `ansible/playbooks/post-mig-change.yml`,
  `ansible/playbooks/update-primary-endpoint.yml`,
  `ansible/playbooks/reseed-rejoin.yml`,
  `ansible/roles/postgresql_data_disk/defaults/main.yml`,
  `ansible/roles/postgresql_runtime/defaults/main.yml`,
  `ansible/roles/postgresql_runtime/templates/pg_hba.conf.j2`,
  `ansible/roles/postgresql_primary_endpoint/defaults/main.yml`,
  `ansible/roles/postgresql_primary_endpoint/tasks/main.yml`,
  `ansible/runbooks/shared-runner.md`, and
  `ansible/tests/verify_contracts.rb`.
- Checks/results: all 33 Ansible YAML files parsed; CIDR/address allow/deny
  fixtures passed; Terraform/Ansible disk and CIDR cross-contract assertion
  passed; image-marker JSON passed; obsolete disk/CIDR/node-label scan passed.
- Blockers: native `ansible-playbook`, `ansible-lint`, and Python Jinja are not
  installed locally. Dynamic inventory, private DNS mutation, replication, and
  reseed remain protected GCP-runner checks; none were attempted here.
- Handoff: Pipeline adds `post-mig-change`, `endpoint-update`, and `reseed`
  operations and passes the exact CIDR/DNS/confirmation fields documented in
  `ansible/runbooks/shared-runner.md`. Terraform publishes device name/path,
  environment CIDR lists, DNS fields, runner SSH CIDRs, and target tag.
- Next action: independent re-review against the coordinator's replacement
  baseline; affected cloud behavior remains explicitly unverified.

## 2026-11-25 strict native lint repair

- Resumed from independent validation P1: all eight native syntax checks pass,
  but pinned `ansible-lint==24.10.0` reports 69 fatal findings across privilege,
  idempotency, handler, play-name, shared-variable, and run-once rules.
- Scope: fix correctness/idempotency findings and use only narrow documented
  suppressions where accepted cross-role/Pipeline variable names or deliberate
  coordinator tasks cannot be renamed.
- Next action: reproduce with exact pinned tools under `/tmp`, repair owned
  files, and require all syntax checks plus full `ansible-lint ansible` to pass.

### Completion (2026-11-26)

- Completed: reproduced all 69 fatal findings with `ansible-core==2.17.7`
  and `ansible-lint==24.10.0`, then reduced the residual counts from
  `partial-become=16`, `name[play]=2`, `var-naming=38`,
  `no-changed-when=4`, `no-handler=1`, and `run-once=8` to zero. Explicit
  privilege escalation now accompanies every `become_user`; destructive or
  installation commands declare their mutation; systemd reload is a notified
  handler flushed before service start.
- Suppressions: inline `var-naming[no-role-prefix]` applies only to accepted
  cross-role image/runtime/onboarding/DNS input names; inline
  `run-once[task]` applies only to delegated coordinator checks over aggregate
  dynamic groups or one runner-side DNS preflight; `name[play]` applies only
  to the two import-only entries in `post-mig-change.yml`. No lint rule is
  globally skipped. One intermediate YAML line-length finding was corrected;
  no residual finding is suppressed beyond those explicit contract cases.
- Interface change consumed: accepted R3 failover confirmation is now exactly
  `PROMOTE:<db_cluster>:<failover_target_node_id>` in assertion, runner
  example, and the expected confirmation passed to primary-endpoint DNS
  reconciliation. `verify_contracts.rb` protects all three representations.
- Files changed: `ansible/playbooks/customer-databases.yml`,
  `ansible/playbooks/maintenance.yml`, `ansible/playbooks/manual-failover.yml`,
  `ansible/playbooks/post-mig-change.yml`,
  `ansible/playbooks/reseed-rejoin.yml`,
  `ansible/playbooks/runtime-configure.yml`,
  `ansible/playbooks/update-primary-endpoint.yml`, defaults under
  `ansible/roles/{image_agents,image_marker,postgresql_customer_databases,postgresql_data_disk,postgresql_maintenance,postgresql_packages,postgresql_primary_endpoint,postgresql_runtime}/defaults/main.yml`,
  `ansible/roles/image_agents/tasks/main.yml`,
  `ansible/roles/postgresql_customer_databases/tasks/manage_customer.yml`,
  `ansible/roles/postgresql_runtime/tasks/main.yml`,
  `ansible/roles/postgresql_runtime/handlers/main.yml`,
  `ansible/runbooks/shared-runner.md`, and
  `ansible/tests/verify_contracts.rb`.
- Verification: exact pinned `ansible-lint ansible` passed with 0 failures and
  0 warnings on 44 files at the production profile; all eight playbooks passed
  `ansible-playbook --syntax-check` with the synthetic inventory (only expected
  warnings for runtime-created groups); `ruby ansible/tests/verify_contracts.rb`
  passed; all 33 YAML files parsed; network-filter allow/deny fixtures passed;
  public-key-material boundary scan returned no matches.
- Blockers: no local blocker. Dynamic GCE inventory, PostgreSQL mutation,
  failover/reseed, and private Cloud DNS mutation still require the protected
  authenticated runner and were not executed.
- Handoff: Pipeline consumes R3's exact target-bound confirmation string and
  may rerun its wrapper/full checks; independent validation may re-review the
  replacement coordinator baseline.
- Next action: none in the Ansible workstream pending independent re-review or
  authenticated protected-runner validation.
