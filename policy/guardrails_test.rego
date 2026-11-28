package terraform.guardrails

import rego.v1

change(address, resource_type, after, after_unknown) := {
	"address": address,
	"mode": "managed",
	"type": resource_type,
	"change": {
		"actions": ["create"],
		"after": after,
		"after_unknown": after_unknown,
	},
}

allow_plan := {"resource_changes": [
	change(
		"module.cluster.module.cluster.google_container_cluster.primary", "google_container_cluster", {"private_cluster_config": [{"enable_private_nodes": true, "enable_private_endpoint": false}]},
		{},
	),
	change(
		"module.cluster.module.cluster.google_container_node_pool.pools[\"karpenter-bootstrap\"]", "google_container_node_pool", {"name": "karpenter-bootstrap"},
		{},
	),
	change(
		"module.postgresql.google_compute_instance_template.postgresql", "google_compute_instance_template", {
			"disk": [{"boot": true, "source_image": "projects/example-image/global/images/postgresql-16-20261124"}],
			"network_interface": [{"subnetwork": "projects/example-network/regions/us-central1/subnetworks/prod"}],
		},
		{},
	),
	change(
		"module.postgresql.google_compute_region_instance_group_manager.postgresql", "google_compute_region_instance_group_manager", {
			"target_size": 2,
			"stateful_disk": [{"device_name": "postgres-data", "delete_rule": "NEVER"}],
			"update_policy": [{"instance_redistribution_type": "NONE"}],
		},
		{},
	),
	change(
		"google_storage_bucket.terraform_state", "google_storage_bucket", {
			"uniform_bucket_level_access": true,
			"public_access_prevention": "enforced",
			"versioning": [{"enabled": true}],
		},
		{},
	),
	change(
		"google_storage_bucket_iam_member.terraform_state", "google_storage_bucket_iam_member", {
			"role": "roles/storage.objectAdmin",
			"member": "serviceAccount:terraform@example-platform.iam.gserviceaccount.com",
		},
		{},
	),
]}

deny_plan := {"resource_changes": [
	change(
		"module.cluster.module.cluster.google_container_cluster.primary", "google_container_cluster", {"private_cluster_config": [{"enable_private_nodes": false, "enable_private_endpoint": true}]},
		{},
	),
	change("module.cluster.module.cluster.google_container_node_pool.pools[\"wrong-name\"]", "google_container_node_pool", {"name": "wrong-name"}, {}),
	change(
		"module.postgresql.google_compute_instance_template.postgresql", "google_compute_instance_template", {
			"disk": [{"boot": true, "source_image": "projects/example-image/global/images/family/postgresql-16"}],
			"network_interface": [{"access_config": [{}]}],
		},
		{},
	),
	change(
		"module.postgresql.google_compute_region_instance_group_manager.postgresql", "google_compute_region_instance_group_manager", {
			"target_size": 3,
			"stateful_disk": [{"device_name": "postgres-data", "delete_rule": "ON_PERMANENT_INSTANCE_DELETION"}],
			"update_policy": [{"instance_redistribution_type": "PROACTIVE"}],
		},
		{},
	),
	change(
		"google_storage_bucket.terraform_state", "google_storage_bucket", {
			"uniform_bucket_level_access": false,
			"public_access_prevention": "inherited",
			"versioning": [{"enabled": false}],
		},
		{},
	),
	change(
		"google_project_iam_binding.bad", "google_project_iam_binding", {
			"role": "roles/owner",
			"members": ["allAuthenticatedUsers"],
		},
		{},
	),
]}

unknown_plan := {"resource_changes": [
	change(
		"module.cluster.module.cluster.google_container_cluster.primary", "google_container_cluster", {"private_cluster_config": [{"enable_private_endpoint": false}]},
		{"private_cluster_config": [{"enable_private_nodes": true}]},
	),
	change("module.cluster.module.cluster.google_container_node_pool.pools[\"bootstrap\"]", "google_container_node_pool", {}, {"name": true}),
	change(
		"module.postgresql.google_compute_instance_template.postgresql", "google_compute_instance_template", {
			"disk": [{"boot": true}],
			"network_interface": [{}],
		},
		{"disk": [{"source_image": true}], "network_interface": [{"access_config": true}]},
	),
	change("module.postgresql.google_compute_region_instance_group_manager.postgresql", "google_compute_region_instance_group_manager", {}, {
		"target_size": true,
		"stateful_disk": true,
		"update_policy": [{"instance_redistribution_type": true}],
	}),
	change("google_storage_bucket.terraform_state", "google_storage_bucket", {}, {
		"uniform_bucket_level_access": true,
		"public_access_prevention": true,
		"versioning": true,
	}),
	change("google_project_iam_member.unknown", "google_project_iam_member", {}, {"role": true, "member": true}),
]}

test_allow_plan_has_no_denies if {
	violations := deny with input as allow_plan
	count(violations) == 0
}

test_deny_plan_covers_every_control if {
	violations := deny with input as deny_plan
	actual := {violation.policy | some violation in violations}
	expected := {
		"GKE_PRIVATE_NODES_PUBLIC_ENDPOINT",
		"GKE_KARPENTER_BOOTSTRAP_POOL",
		"POSTGRES_MIG_TARGET_SIZE",
		"POSTGRES_STATEFUL_DISK_DELETE_RULE",
		"POSTGRES_DISABLE_REDISTRIBUTION",
		"POSTGRES_NO_EXTERNAL_IP",
		"POSTGRES_EXACT_IMAGE",
		"STATE_BUCKET_PROTECTION",
		"IAM_NO_PRIMITIVE_ROLES",
		"IAM_NO_WILDCARD_MEMBERS",
	}
	count(expected - actual) == 0
}

test_unknown_mandatory_values_fail_closed if {
	violations := deny with input as unknown_plan
	actual := {violation.policy | some violation in violations}
	expected := {
		"GKE_PRIVATE_NODES_PUBLIC_ENDPOINT",
		"GKE_KARPENTER_BOOTSTRAP_POOL",
		"POSTGRES_MIG_TARGET_SIZE",
		"POSTGRES_STATEFUL_DISK_DELETE_RULE",
		"POSTGRES_DISABLE_REDISTRIBUTION",
		"POSTGRES_NO_EXTERNAL_IP",
		"POSTGRES_EXACT_IMAGE",
		"STATE_BUCKET_PROTECTION",
		"IAM_ROLE_MUST_BE_KNOWN",
		"IAM_MEMBER_MUST_BE_KNOWN",
	}
	count(expected - actual) == 0
}
