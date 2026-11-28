# PostgreSQL MIG automation

This directory separates immutable image construction from runtime database
configuration for the two-instance PostgreSQL stateful managed instance group.

## Boundaries

- `playbooks/image-build.yml` is the only Packer entrypoint. It installs the
  PostgreSQL binaries, hardening, guest/observability agents, empty runtime
  directories, configuration templates, and an image marker. It does not
  initialize a database, choose a node role, or contain credentials.
- `playbooks/runtime-configure.yml` initializes and mounts the stateful data
  disk, configures the initial primary and replica, and enables asynchronous
  physical streaming replication. Existing initialized nodes are never
  reassigned from their current role by this playbook.
- `playbooks/post-mig-change.yml` is the protected post-create/post-replacement
  entrypoint. It runs runtime configuration and role verification before
  reconciling the stable writer endpoint; it never provisions infrastructure.
- `playbooks/customer-databases.yml` manages customer databases and roles from
  an allow-listed definition whose passwords are supplied through runner
  environment variables.
- `playbooks/maintenance.yml` applies a controlled PostgreSQL restart to
  replicas before the primary.
- `playbooks/manual-failover.yml` is an explicit, confirmation-gated operation.
  It promotes a healthy replica after stopping/fencing the former primary and
  then updates the confirmation-gated stable private Cloud DNS endpoint.
- `playbooks/reseed-rejoin.yml` destructively re-clones only an explicitly
  fenced former primary and verifies that it rejoins in recovery.
- `playbooks/update-primary-endpoint.yml` repairs or initializes the stable
  writer endpoint after discovering exactly one live primary.

The production runner uses `inventories/gcp_compute.yml`, stable GCE labels,
private instance addresses, and Application Default Credentials from its
Workload Identity. The checked-in synthetic inventory uses documentation-only
addresses and is for inventory inspection and syntax checks only; playbooks
that modify hosts must never be run against it.

## Local validation

```bash
python3 -m pip install -r ansible/requirements.txt
ansible-galaxy collection install -r ansible/requirements.yml \
  -p ansible/.collections
ANSIBLE_CONFIG=ansible/ansible.cfg \
  ansible-playbook -i ansible/inventories/synthetic/hosts.yml \
  ansible/playbooks/image-build.yml --syntax-check
```

See `runbooks/shared-runner.md` for the protected runtime commands and required
job inputs.
