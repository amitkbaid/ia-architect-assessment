# Accepted Terraform Plan to OPA Contract

Status: accepted by the coordinator on 2026-11-24.

Consumer: OPA policy workstream and authenticated planning pipeline.

## Mapping rules

Policies key primarily on Terraform plan `resource_changes[*].type` and `change.after` attributes. Addresses are used only where the resource role cannot be determined safely by type/attributes. Policies must not depend on unstable nested addresses inside community modules.

Stable direct-resource addresses/prefixes include:

- `module.postgresql.google_compute_instance_template.postgresql`
- `module.postgresql.google_compute_region_instance_group_manager.postgresql`
- `module.environment.google_service_account.runtime[...]`
- `module.environment.google_compute_subnetwork_iam_member.cloud_run_network_user`
- `module.cluster.google_service_account.karpenter_controller`
- `module.cluster.google_project_iam_custom_role.karpenter_controller`
- `module.cluster.google_project_iam_member.karpenter_controller`
- `module.cluster.google_project_iam_member.karpenter_node`
- `module.cluster.google_service_account_iam_member.karpenter_attach_node_identity`
- `module.cluster.google_service_account_iam_member.karpenter_workload_identity`
- `module.cluster.google_compute_subnetwork_iam_member.karpenter_controller`
- `google_storage_bucket.terraform_state`
- `google_storage_bucket_iam_member.terraform_state`
- `google_folder.platform[...]`
- `google_project_service.platform[...]`
- `google_service_account.controller[...]`

Community-module boundaries include:

- `module.shared_vpc.module.network`
- `module.shared_vpc.module.cloud_router[...]`
- `module.cluster.module.cluster`
- `module.environment.module.project`
- `module.project.module.project`

## Mandatory plan controls

- GKE `private_cluster_config.enable_private_nodes` is `true`.
- GKE `private_cluster_config.enable_private_endpoint` is `false`.
- The fixed managed bootstrap node pool is named `karpenter-bootstrap`.
- PostgreSQL regional MIG target size is exactly `2`.
- PostgreSQL stateful data-disk delete rule is `NEVER`.
- PostgreSQL proactive redistribution is disabled.
- PostgreSQL instance template has no external `access_config`.
- The database source image is an exact `/global/images/` reference rather than a family.
- The state bucket uses uniform bucket-level access, public access prevention, and versioning.
- IAM changes deny primitive/basic roles and wildcard members where prohibited by the policy package.

Unknown values for mandatory controls fail closed. Test fixtures must cover allow, deny, and unknown-value behavior. Public fixtures are synthetic and sanitized; real plan JSON and binary plans are not repository or public CI artifacts.
