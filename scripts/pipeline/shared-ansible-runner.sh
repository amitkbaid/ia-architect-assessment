#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"

if [[ $# -ne 6 ]]; then
  echo 'usage: shared-ansible-runner.sh <operation> <environment> <db-cluster> <terraform-output-json> <managed-instance-id> <confirmation>' >&2
  exit 64
fi

operation="$1"
environment="$2"
db_cluster="$3"
terraform_output_json="$4"
managed_instance_id="$5"
confirmation="$6"

[[ "${environment}" =~ ^(dev|stage|uat|prod)$ ]] || { echo 'error: invalid environment' >&2; exit 64; }
[[ "${db_cluster}" =~ ^[a-z][a-z0-9-]{0,31}$ ]] || { echo 'error: invalid database cluster' >&2; exit 64; }
[[ -f "${terraform_output_json}" ]] || { echo 'error: protected Terraform output JSON is required' >&2; exit 66; }
[[ "${GCP_PROJECT_ID:-}" =~ ^[a-z][a-z0-9-]{4,28}[a-z0-9]$ ]] || { echo 'error: GCP_PROJECT_ID is required' >&2; exit 64; }
command -v jq >/dev/null 2>&1 || { echo 'error: jq is required' >&2; exit 127; }

case "${operation}" in
  post-mig-change|endpoint-update)
    [[ "${managed_instance_id}" =~ ^[a-z]([-a-z0-9]{0,61}[a-z0-9])?$ ]] || { echo 'error: an exact GCE managed-instance name is required' >&2; exit 64; }
    expected_confirmation="UPDATE-ENDPOINT:${db_cluster}:${managed_instance_id}"
    ;;
  failover)
    [[ "${managed_instance_id}" =~ ^[a-z]([-a-z0-9]{0,61}[a-z0-9])?$ ]] || { echo 'error: an exact GCE managed-instance name is required' >&2; exit 64; }
    [[ "${environment}" == "prod" || "${AUTOMATED_MAINTENANCE:-0}" == "1" ]] || { echo 'error: failover is restricted to production or the protected automated maintenance path' >&2; exit 65; }
    expected_confirmation="PROMOTE:${db_cluster}:${managed_instance_id}"
    ;;
  reseed)
    [[ "${managed_instance_id}" =~ ^[a-z]([-a-z0-9]{0,61}[a-z0-9])?$ ]] || { echo 'error: an exact GCE managed-instance name is required' >&2; exit 64; }
    expected_confirmation="RESEED:${db_cluster}:${managed_instance_id}"
    ;;
  customer-onboard)
    [[ -z "${managed_instance_id}" ]] || { echo 'error: customer onboarding does not accept an instance input' >&2; exit 64; }
    [[ "${CUSTOMER_ID:-}" =~ ^[a-z][a-z0-9_-]{2,31}$ ]] || { echo 'error: invalid CUSTOMER_ID' >&2; exit 64; }
    [[ "${CUSTOMER_DATABASE:-}" =~ ^[a-z][a-z0-9_]{2,62}$ ]] || { echo 'error: invalid CUSTOMER_DATABASE' >&2; exit 64; }
    [[ "${CUSTOMER_OWNER:-}" =~ ^[a-z][a-z0-9_]{2,62}$ ]] || { echo 'error: invalid CUSTOMER_OWNER' >&2; exit 64; }
    [[ "${CUSTOMER_SCHEMAS_CSV:-}" =~ ^[a-z][a-z0-9_]{2,62}(,[a-z][a-z0-9_]{2,62})*$ ]] || { echo 'error: invalid CUSTOMER_SCHEMAS_CSV' >&2; exit 64; }
    [[ -n "${CUSTOMER_DATABASE_PASSWORD:-}" ]] || { echo 'error: protected customer database password was not injected' >&2; exit 65; }
    expected_confirmation="ONBOARD:${db_cluster}:${CUSTOMER_ID}"
    ;;
  *)
    echo 'error: operation must be post-mig-change, failover, endpoint-update, reseed, or customer-onboard' >&2
    exit 64
    ;;
esac

[[ "${confirmation}" == "${expected_confirmation}" ]] || {
  echo "error: confirmation must exactly equal ${expected_confirmation}" >&2
  exit 65
}

runtime_interface="$(jq -cer '
  (.runtime_interface.value // .runtime_interface) as $r
  | if ($r.postgresql_replication_cidrs | type) != "array" or ($r.postgresql_replication_cidrs | length) == 0 then error("replication CIDRs must be non-empty") else . end
  | if ($r.postgresql_client_cidrs | type) != "array" or ($r.postgresql_client_cidrs | length) == 0 then error("client CIDRs must be non-empty") else . end
  | if (($r.postgresql_replication_cidrs + $r.postgresql_client_cidrs) | unique | length) != (($r.postgresql_replication_cidrs | length) + ($r.postgresql_client_cidrs | length)) then error("CIDR lists must be distinct") else . end
  | if ($r.postgresql_primary_dns_project_id | type) != "string" or ($r.postgresql_primary_dns_project_id | length) == 0 then error("DNS project is required") else . end
  | if ($r.postgresql_primary_dns_managed_zone | type) != "string" or ($r.postgresql_primary_dns_managed_zone | length) == 0 then error("DNS zone is required") else . end
  | if ($r.postgresql_primary_dns_name | type) != "string" or ($r.postgresql_primary_dns_name | endswith(".") | not) then error("absolute primary DNS name is required") else . end
  | if $r.data_device_path != "/dev/disk/by-id/google-postgres-data" then error("unexpected data device path") else . end
  | if $r.update_policy_type != "OPPORTUNISTIC" or $r.replacement_method != "RECREATE" or $r.target_size != 2 then error("unsafe MIG lifecycle contract") else . end
  | $r
' "${terraform_output_json}")" || {
  echo 'error: Terraform runtime_interface failed validation' >&2
  exit 65
}

job_dir="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/ansible-runtime.XXXXXX")"
extra_vars="${job_dir}/extra-vars.json"
cleanup() {
  rm -rf -- "${job_dir}"
}
trap cleanup EXIT

jq -n \
  --argjson runtime "${runtime_interface}" \
  --arg managed_instance_id "${managed_instance_id}" \
  --arg confirmation "${confirmation}" \
  --arg db_cluster "${db_cluster}" \
  --arg operation "${operation}" '
    {
      postgresql_data_device: $runtime.data_device_path,
      postgresql_replication_cidrs: $runtime.postgresql_replication_cidrs,
      postgresql_client_cidrs: $runtime.postgresql_client_cidrs,
      postgresql_primary_dns_project_id: $runtime.postgresql_primary_dns_project_id,
      postgresql_primary_dns_managed_zone: $runtime.postgresql_primary_dns_managed_zone,
      postgresql_primary_dns_name: $runtime.postgresql_primary_dns_name
    }
    + if $operation == "post-mig-change" then {
        postgresql_primary_node_id: $managed_instance_id,
        postgresql_primary_endpoint_confirmation: $confirmation
      }
      elif $operation == "failover" then {
        failover_target_node_id: $managed_instance_id,
        failover_confirmation: $confirmation
      }
      elif $operation == "endpoint-update" then {
        postgresql_primary_endpoint_confirmation: $confirmation
      }
      elif $operation == "reseed" then {
        reseed_target_node_id: $managed_instance_id,
        reseed_confirmation: $confirmation
      } else {
        postgresql_customer_databases: [{
          customer_id: $ENV.CUSTOMER_ID,
          database: $ENV.CUSTOMER_DATABASE,
          owner: $ENV.CUSTOMER_OWNER,
          password_env: "CUSTOMER_DATABASE_PASSWORD",
          schemas: ($ENV.CUSTOMER_SCHEMAS_CSV | split(","))
        }]
      }
      end
  ' >"${extra_vars}"
chmod 600 "${extra_vars}"

if [[ "${PIPELINE_VALIDATE_ONLY:-0}" == "1" ]]; then
  jq -e '
    (.postgresql_replication_cidrs | length) > 0 and
    (.postgresql_client_cidrs | length) > 0 and
    (.postgresql_primary_dns_project_id | length) > 0 and
    (.postgresql_primary_dns_managed_zone | length) > 0 and
    (.postgresql_primary_dns_name | endswith("."))
  ' "${extra_vars}" >/dev/null
  echo "validated ${operation} runtime handoff"
  exit 0
fi

command -v ansible-playbook >/dev/null 2>&1 || { echo 'error: ansible-playbook is required' >&2; exit 127; }

if [[ "${operation}" =~ ^(post-mig-change|reseed)$ && -z "${POSTGRES_REPLICATION_PASSWORD:-}" ]]; then
  echo 'error: replication password was not injected' >&2
  exit 65
fi

export ANSIBLE_CONFIG="${repo_root}/ansible/ansible.cfg"
export ANSIBLE_COLLECTIONS_PATH="${repo_root}/ansible/.collections"
export GCP_ENVIRONMENT="${environment}"
export GCP_DB_CLUSTER="${db_cluster}"
inventory="${repo_root}/ansible/inventories/gcp_compute.yml"
cluster_group="$(printf '%s' "${db_cluster}" | tr '-' '_')"
limit="env_${environment}:&db_cluster_${cluster_group}"

case "${operation}" in
  post-mig-change)
    playbook="${repo_root}/ansible/playbooks/post-mig-change.yml"
    ;;
  failover)
    playbook="${repo_root}/ansible/playbooks/manual-failover.yml"
    limit="${limit},localhost"
    ;;
  endpoint-update)
    playbook="${repo_root}/ansible/playbooks/update-primary-endpoint.yml"
    ;;
  reseed)
    playbook="${repo_root}/ansible/playbooks/reseed-rejoin.yml"
    limit="${limit},localhost"
    ;;
  customer-onboard)
    playbook="${repo_root}/ansible/playbooks/customer-databases.yml"
    ;;
esac

ansible-playbook -i "${inventory}" "${playbook}" \
  --limit "${limit}" \
  --extra-vars "@${extra_vars}"
