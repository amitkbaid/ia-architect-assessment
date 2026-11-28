#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
[[ $# -eq 3 ]] || { echo 'usage: execute-onboarding-request.sh <request.yaml> <database-output.json> <known-hosts>' >&2; exit 64; }
request_file="$1"
database_output="$2"
known_hosts="$3"
request="$(ruby "${repo_root}/scripts/pipeline/validate-operation-request.rb" onboarding "${request_file}")"

customer_id="$(jq -er '.customer_id' <<<"${request}")"
environment="$(jq -er '.environment' <<<"${request}")"
project="$(jq -er '.project_id' <<<"${request}")"
db_cluster="$(jq -er '.db_cluster' <<<"${request}")"
runtime="$(jq -cer '.runtime_interface.value // .runtime_interface' "${database_output}")"
[[ "${project}" == "$(jq -er '.project_id' <<<"${runtime}")" ]] || { echo 'error: onboarding project does not match protected Terraform output' >&2; exit 65; }
[[ "${db_cluster}" == "$(jq -er '.name' <<<"${runtime}")" ]] || { echo 'error: onboarding database cluster does not match protected Terraform output' >&2; exit 65; }
placement_count="$(find "${repo_root}/gitops/environments/${environment}" -path "*/customers/${customer_id}/customer.yaml" -type f | wc -l | tr -d ' ')"
[[ "${placement_count}" == "1" ]] || { echo "error: onboarding requires exactly one matching GitOps placement, found ${placement_count}" >&2; exit 65; }

export CUSTOMER_ID="${customer_id}"
export CUSTOMER_DATABASE="$(jq -er '.database' <<<"${request}")"
export CUSTOMER_OWNER="$(jq -er '.owner' <<<"${request}")"
export CUSTOMER_SCHEMAS_CSV="$(jq -er '.schemas | join(",")' <<<"${request}")"
password_secret="$(jq -er '.password_secret' <<<"${request}")"
export CUSTOMER_DATABASE_PASSWORD="$(gcloud secrets versions access latest --project="${project}" --secret="${password_secret}")"
export GCP_PROJECT_ID="${project}"
export ANSIBLE_SSH_ARGS="-o UserKnownHostsFile=${known_hosts} -o StrictHostKeyChecking=yes"

"${repo_root}/scripts/pipeline/shared-ansible-runner.sh" customer-onboard "${environment}" "${db_cluster}" \
  "${database_output}" '' "ONBOARD:${db_cluster}:${customer_id}"
unset CUSTOMER_DATABASE_PASSWORD
echo "Customer ${customer_id} database onboarding reconciled for ${environment}."
