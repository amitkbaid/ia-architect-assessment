package terraform.guardrails

import rego.v1

# This package evaluates the stable, sanitized Terraform plan JSON contract.
# It intentionally keys on resource type and change.after, using a stable
# address only when a type alone cannot identify the PostgreSQL or state-bucket
# role safely.

primitive_roles := {"roles/owner", "roles/editor", "roles/viewer"}
wildcard_members := {"allUsers", "allAuthenticatedUsers", "*"}

planned(rc) if {
	rc.mode == "managed"
	rc.change.after != null
}

unknown_below(change, key) if {
	[path, value] := walk(object.get(change, "after_unknown", {}))
	some index
	path[index] == key
	value == true
}

postgres_template(rc) if {
	rc.type == "google_compute_instance_template"
	startswith(rc.address, "module.postgresql.google_compute_instance_template.postgresql")
}

postgres_mig(rc) if {
	rc.type == "google_compute_region_instance_group_manager"
	startswith(rc.address, "module.postgresql.google_compute_region_instance_group_manager.postgresql")
}

state_bucket(rc) if {
	rc.type == "google_storage_bucket"
	rc.address == "google_storage_bucket.terraform_state"
}

iam_member_or_binding(rc) if {
	regex.match("^google_.*_iam_(member|binding)$", rc.type)
}

exact_image_reference(image) if {
	is_string(image)
	regex.match("^(https://www[.]googleapis[.]com/compute/(v1|beta)/)?projects/[^/]+/global/images/[^/]+$", image)
	not contains(image, "/global/images/family/")
}

gke_private_config_valid(rc) if {
	configs := object.get(rc.change.after, "private_cluster_config", [])
	count(configs) > 0
	config := configs[0]
	object.get(config, "enable_private_nodes", null) == true
	object.get(config, "enable_private_endpoint", null) == false
	not unknown_below(rc.change, "enable_private_nodes")
	not unknown_below(rc.change, "enable_private_endpoint")
}

bootstrap_pool_present if {
	some rc in input.resource_changes
	planned(rc)
	rc.type == "google_container_node_pool"
	object.get(rc.change.after, "name", null) == "karpenter-bootstrap"
	not unknown_below(rc.change, "name")
}

postgres_stateful_disk_valid(rc) if {
	disks := object.get(rc.change.after, "stateful_disk", [])
	some disk in disks
	object.get(disk, "device_name", null) == "postgres-data"
	object.get(disk, "delete_rule", null) == "NEVER"
	not unknown_below(rc.change, "stateful_disk")
	not unknown_below(rc.change, "delete_rule")
}

postgres_redistribution_disabled(rc) if {
	policies := object.get(rc.change.after, "update_policy", [])
	count(policies) > 0
	policy := policies[0]
	object.get(policy, "instance_redistribution_type", null) == "NONE"
	not unknown_below(rc.change, "instance_redistribution_type")
}

postgres_has_no_external_access(rc) if {
	interfaces := object.get(rc.change.after, "network_interface", [])
	count(interfaces) > 0
	every interface in interfaces {
		count(object.get(interface, "access_config", [])) == 0
	}
	not unknown_below(rc.change, "access_config")
}

postgres_uses_exact_image(rc) if {
	disks := object.get(rc.change.after, "disk", [])
	some disk in disks
	object.get(disk, "boot", false) == true
	exact_image_reference(object.get(disk, "source_image", null))
	not unknown_below(rc.change, "source_image")
}

state_bucket_controls_valid(rc) if {
	object.get(rc.change.after, "uniform_bucket_level_access", null) == true
	object.get(rc.change.after, "public_access_prevention", null) == "enforced"
	versions := object.get(rc.change.after, "versioning", [])
	count(versions) > 0
	object.get(versions[0], "enabled", null) == true
	not unknown_below(rc.change, "uniform_bucket_level_access")
	not unknown_below(rc.change, "public_access_prevention")
	not unknown_below(rc.change, "versioning")
	not unknown_below(rc.change, "enabled")
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	rc.type == "google_container_cluster"
	not gke_private_config_valid(rc)
	violation := {
		"policy": "GKE_PRIVATE_NODES_PUBLIC_ENDPOINT",
		"address": rc.address,
		"message": "GKE must use private nodes and retain the authorized public control-plane endpoint; unknown values fail closed.",
	}
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	rc.type == "google_container_cluster"
	not bootstrap_pool_present
	violation := {
		"policy": "GKE_KARPENTER_BOOTSTRAP_POOL",
		"address": rc.address,
		"message": "A GKE cluster plan must include the fixed managed node pool named karpenter-bootstrap.",
	}
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	postgres_mig(rc)
	object.get(rc.change.after, "target_size", null) != 2
	violation := {
		"policy": "POSTGRES_MIG_TARGET_SIZE",
		"address": rc.address,
		"message": "The PostgreSQL regional MIG target size must be exactly 2; unknown values fail closed.",
	}
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	postgres_mig(rc)
	not postgres_stateful_disk_valid(rc)
	violation := {
		"policy": "POSTGRES_STATEFUL_DISK_DELETE_RULE",
		"address": rc.address,
		"message": "The postgres-data stateful disk must use delete_rule NEVER; unknown values fail closed.",
	}
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	postgres_mig(rc)
	not postgres_redistribution_disabled(rc)
	violation := {
		"policy": "POSTGRES_DISABLE_REDISTRIBUTION",
		"address": rc.address,
		"message": "The PostgreSQL regional MIG must disable proactive redistribution with instance_redistribution_type NONE.",
	}
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	postgres_template(rc)
	not postgres_has_no_external_access(rc)
	violation := {
		"policy": "POSTGRES_NO_EXTERNAL_IP",
		"address": rc.address,
		"message": "PostgreSQL network interfaces must not contain access_config; unknown values fail closed.",
	}
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	postgres_template(rc)
	not postgres_uses_exact_image(rc)
	violation := {
		"policy": "POSTGRES_EXACT_IMAGE",
		"address": rc.address,
		"message": "The PostgreSQL boot disk must use an immutable project/global/images image reference, never an image family or unknown value.",
	}
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	state_bucket(rc)
	not state_bucket_controls_valid(rc)
	violation := {
		"policy": "STATE_BUCKET_PROTECTION",
		"address": rc.address,
		"message": "The Terraform state bucket must enforce UBLA, public-access prevention, and object versioning; unknown values fail closed.",
	}
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	iam_member_or_binding(rc)
	role := object.get(rc.change.after, "role", null)
	role in primitive_roles
	violation := {
		"policy": "IAM_NO_PRIMITIVE_ROLES",
		"address": rc.address,
		"message": sprintf("Primitive IAM role %q is prohibited.", [role]),
	}
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	iam_member_or_binding(rc)
	unknown_below(rc.change, "role")
	violation := {
		"policy": "IAM_ROLE_MUST_BE_KNOWN",
		"address": rc.address,
		"message": "IAM role is unknown in the plan; mandatory IAM controls fail closed.",
	}
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	iam_member_or_binding(rc)
	member := object.get(rc.change.after, "member", null)
	member in wildcard_members
	violation := {
		"policy": "IAM_NO_WILDCARD_MEMBERS",
		"address": rc.address,
		"message": sprintf("Wildcard IAM member %q is prohibited.", [member]),
	}
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	iam_member_or_binding(rc)
	members := object.get(rc.change.after, "members", [])
	some member in members
	member in wildcard_members
	violation := {
		"policy": "IAM_NO_WILDCARD_MEMBERS",
		"address": rc.address,
		"message": sprintf("Wildcard IAM member %q is prohibited.", [member]),
	}
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	iam_member_or_binding(rc)
	unknown_below(rc.change, "member")
	violation := {
		"policy": "IAM_MEMBER_MUST_BE_KNOWN",
		"address": rc.address,
		"message": "IAM member is unknown in the plan; mandatory IAM controls fail closed.",
	}
}

deny contains violation if {
	some rc in input.resource_changes
	planned(rc)
	iam_member_or_binding(rc)
	unknown_below(rc.change, "members")
	violation := {
		"policy": "IAM_MEMBER_MUST_BE_KNOWN",
		"address": rc.address,
		"message": "IAM members are unknown in the plan; mandatory IAM controls fail closed.",
	}
}
