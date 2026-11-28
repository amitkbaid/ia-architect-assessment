# PostgreSQL GCE image factory

This Packer template creates the immutable boot image used by the PostgreSQL stateful managed instance group. It runs a private temporary VM in the platform service project, attached to a Shared VPC subnet, then publishes the image to the selected image project.

The image contains only the operating-system baseline, PostgreSQL packages, guest/observability agents, directories, and configuration templates. It must never contain a PostgreSQL data directory, credentials, primary/replica state, or customer databases. Runtime Ansible initializes the stateful data disk and configures the node after the MIG starts it.

## Immutable versioning

An image is named:

```text
platform-postgresql-<major>-<content_version>
```

For example, `platform-postgresql-16-v20261124-1042-1`. The protected workflow derives `content_version`, `build_id`, and `source_commit` from the merged GitHub run and commit, so a retry cannot reuse an image name. The family `platform-postgresql-16` is published only as an operator convenience; Terraform must consume the immutable image reference from the manifest, never the family.

The exact Terraform input is:

```text
.builds[the last run].custom_data.image_self_link
```

Its canonical form is:

```text
projects/<image-project>/global/images/<immutable-image-name>
```

The checked-in sample can be exercised without credentials:

```bash
packer/postgresql/scripts/read-image-reference.sh \
  packer/postgresql/examples/packer-manifest.example.json
```

The real `packer-manifest.json` and its optional pipeline-generated SHA-256 file are ignored. A checksum must be generated after Packer closes the manifest; it cannot be embedded in the file it hashes.

## Local checks

Packer 1.14 or later is required because official plugin installation is resolved through the HashiCorp release site. The Google Compute plugin is pinned to `1.2.9`; the Ansible plugin is pinned to `1.1.6`. Initial plugin and Ansible collection installation requires network access but no GCP credentials:

```bash
ansible-galaxy collection install \
  -r ansible/requirements.yml \
  -p ansible/.collections
cd packer/postgresql
packer init .
packer fmt -check .
packer validate -syntax-only -var-file=example.pkrvars.hcl .
```

An actual image build is intentionally not part of public or local validation. The gated authenticated pipeline supplies documentation-safe variables from its protected environment and executes:

```bash
packer build -var-file=<protected.pkrvars.hcl> .
sha256sum packer-manifest.json > packer-manifest.json.sha256
```

The Packer process obtains short-lived Google credentials from workload identity federation. No account file or access token is accepted by the template. The temporary VM has no external IP and requires private runner connectivity plus Cloud NAT for package repositories.

The checked-in variables deliberately reuse the Shared VPC platform subnet created by the Terraform example:

```text
projects/acme-network-example/regions/asia-south1/subnetworks/platform-shared-platform
```

There is no separately invented image-build subnet. The protected variables file should take the corresponding platform-subnet self-link from the networking root output for the target deployment.

## Build-time Ansible handoff

The build invokes only `ansible/playbooks/image-build.yml`. It passes two non-secret values: `postgresql_major_version` and `content_version`. The playbook installs the accepted image content and creates `/etc/platform/image-build.json`; runtime-only variables are rejected by that playbook. Packer does not invoke any runtime database playbook.

Host-key checking is disabled only inside the Ansible provisioner because the Packer plugin creates a one-use inventory and SSH proxy for the ephemeral builder. Packer's GCE communicator itself uses an OS Login temporary key, disables agent forwarding, and clears the temporary authorized key before publishing the image.
