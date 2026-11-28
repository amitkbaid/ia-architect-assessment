#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"

usage() {
  cat >&2 <<'EOF'
usage: authenticated-terraform-plan.sh <terraform-root> <protected-tfvars> <state-bucket> <protected-plan-gcs-uri>

Creates one pull-request review plan, renders that exact plan to JSON,
evaluates it with OPA, and stores the binary/JSON/checksum only in a protected
GCS location. The merge workflow deliberately creates a fresh plan from main
and current state before applying that new exact plan.
EOF
  exit 64
}

[[ $# -eq 4 ]] || usage
terraform_root="$1"
tfvars_file="$2"
state_bucket="$3"
protected_plan_uri="${4%/}"

for tool in terraform opa gcloud sha256sum; do
  command -v "${tool}" >/dev/null 2>&1 || {
    printf 'error: required tool not found: %s\n' "${tool}" >&2
    exit 127
  }
done

case "${terraform_root}" in
  terraform/roots/*) ;;
  *) echo 'error: terraform root must be under terraform/roots/' >&2; exit 64 ;;
esac
[[ -d "${repo_root}/${terraform_root}" ]] || { echo 'error: Terraform root does not exist' >&2; exit 66; }
[[ -f "${tfvars_file}" ]] || { echo 'error: protected tfvars file does not exist' >&2; exit 66; }
[[ "${state_bucket}" =~ ^[a-z0-9][a-z0-9._-]{1,61}[a-z0-9]$ ]] || { echo 'error: invalid state bucket name' >&2; exit 64; }
[[ "${protected_plan_uri}" =~ ^gs://[a-z0-9][a-z0-9._-]{1,61}[a-z0-9]/[^[:space:]]+$ ]] || {
  echo 'error: protected plan location must be a non-root gs:// URI' >&2
  exit 64
}

plan_dir="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/ia-tfplan.XXXXXX")"
chmod 700 "${plan_dir}"
trap 'rm -rf "${plan_dir}"' EXIT

plan_file="${plan_dir}/tfplan"
plan_json="${plan_dir}/tfplan.json"
plan_log="${plan_dir}/plan.log"
checksum="${plan_dir}/tfplan.sha256"
root_path="${repo_root}/${terraform_root}"

terraform -chdir="${root_path}" init \
  -reconfigure \
  -input=false \
  -backend-config="bucket=${state_bucket}" \
  -no-color >/dev/null
terraform -chdir="${root_path}" validate -no-color

set +e
terraform -chdir="${root_path}" plan \
  -input=false \
  -lock-timeout=5m \
  -no-color \
  -out="${plan_file}" \
  -var-file="${tfvars_file}" >"${plan_log}" 2>&1
plan_status=$?
set -e
if [[ ${plan_status} -ne 0 ]]; then
  echo 'error: Terraform planning failed; protected runner log retained only until job cleanup' >&2
  exit "${plan_status}"
fi

terraform -chdir="${root_path}" show -json "${plan_file}" >"${plan_json}"
"${repo_root}/policy/bin/evaluate.sh" "${plan_json}"
(
  cd "${plan_dir}"
  sha256sum tfplan >tfplan.sha256
)

run_id="${GITHUB_RUN_ID:-manual}-$(date -u +%Y%m%dT%H%M%SZ)"
root_key="$(printf '%s' "${terraform_root}" | tr '/' '_')"
destination="${protected_plan_uri}/${run_id}/${root_key}"

gcloud storage cp --quiet "${plan_file}" "${destination}/tfplan"
gcloud storage cp --quiet "${plan_json}" "${destination}/tfplan.json"
gcloud storage cp --quiet "${checksum}" "${destination}/tfplan.sha256"

echo "OPA accepted the exact binary plan. Protected artifact prefix: ${destination}"
echo 'This is PR review evidence only; the main-branch workflow will re-plan before apply.'
