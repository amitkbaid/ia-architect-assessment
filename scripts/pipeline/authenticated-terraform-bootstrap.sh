#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
root_path="${repo_root}/terraform/roots/bootstrap"

[[ $# -eq 4 ]] || {
  echo 'usage: authenticated-terraform-bootstrap.sh <protected-tfvars> <state-bucket> <protected-evidence-gcs-uri> <protected-interface-gcs-uri>' >&2
  exit 64
}

tfvars_file="$1"
state_bucket="$2"
evidence_uri="${3%/}"
interface_uri="${4%/}"
[[ -f "${tfvars_file}" ]] || { echo 'error: bootstrap tfvars not found' >&2; exit 66; }

work_dir="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/ia-bootstrap.XXXXXX")"
trap 'rm -rf "${work_dir}"; rm -f "${root_path}/backend.tf"' EXIT
plan_file="${work_dir}/tfplan"
plan_json="${work_dir}/tfplan.json"
destination="${evidence_uri}/${GITHUB_RUN_ID:-manual}-${GITHUB_RUN_ATTEMPT:-1}-${GITHUB_SHA:-unknown}/terraform_roots_bootstrap"

if gcloud storage buckets describe "gs://${state_bucket}" >/dev/null 2>&1; then
  cp "${root_path}/backend.gcs.tf.example" "${root_path}/backend.tf"
  terraform -chdir="${root_path}" init -reconfigure -input=false -backend-config="bucket=${state_bucket}" -no-color >/dev/null
  first_apply=0
else
  terraform -chdir="${root_path}" init -input=false -no-color >/dev/null
  first_apply=1
fi

terraform -chdir="${root_path}" validate -no-color
terraform -chdir="${root_path}" plan -input=false -lock-timeout=5m -no-color -out="${plan_file}" -var-file="${tfvars_file}"
terraform -chdir="${root_path}" show -json "${plan_file}" >"${plan_json}"
"${repo_root}/policy/bin/evaluate.sh" "${plan_json}"
(cd "${work_dir}" && sha256sum tfplan >tfplan.sha256)
terraform -chdir="${root_path}" apply -input=false -no-color -auto-approve "${plan_file}"

if [[ "${first_apply}" == 1 ]]; then
  cp "${root_path}/backend.gcs.tf.example" "${root_path}/backend.tf"
  terraform -chdir="${root_path}" init -migrate-state -force-copy -input=false -backend-config="bucket=${state_bucket}" -no-color >/dev/null
fi

terraform -chdir="${root_path}" output -json >"${work_dir}/outputs.json"
# The first apply creates the state bucket. Persist the already policy-accepted
# bootstrap evidence only after that bucket exists; the exact plan remains in
# the protected runner workspace until this upload completes.
gcloud storage cp --quiet "${plan_file}" "${destination}/tfplan"
gcloud storage cp --quiet "${plan_json}" "${destination}/tfplan.json"
gcloud storage cp --quiet "${work_dir}/tfplan.sha256" "${destination}/tfplan.sha256"
gcloud storage cp --quiet "${work_dir}/outputs.json" "${destination}/outputs.json"
gcloud storage cp --quiet "${work_dir}/outputs.json" "${interface_uri}/terraform_roots_bootstrap.json"
echo "Bootstrap applied and state is in gs://${state_bucket}/terraform/roots/bootstrap. Evidence: ${destination}"
