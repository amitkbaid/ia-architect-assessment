#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"

[[ $# -eq 5 ]] || {
  echo 'usage: authenticated-terraform-apply.sh <terraform-root> <protected-tfvars> <state-bucket> <protected-evidence-gcs-uri> <protected-interface-gcs-uri>' >&2
  exit 64
}

terraform_root="$1"
tfvars_file="$2"
state_bucket="$3"
protected_evidence_uri="${4%/}"
protected_interface_uri="${5%/}"

for tool in terraform opa gcloud sha256sum jq; do
  command -v "${tool}" >/dev/null 2>&1 || { echo "error: required tool not found: ${tool}" >&2; exit 127; }
done

case "${terraform_root}" in terraform/roots/*) ;; *) echo 'error: invalid Terraform root' >&2; exit 64 ;; esac
[[ "${terraform_root}" != "terraform/roots/bootstrap" ]] || { echo 'error: bootstrap uses the separately protected initial-bootstrap procedure' >&2; exit 64; }
[[ -d "${repo_root}/${terraform_root}" && -f "${tfvars_file}" ]] || { echo 'error: root or tfvars file does not exist' >&2; exit 66; }
[[ "${state_bucket}" =~ ^[a-z0-9][a-z0-9._-]{1,61}[a-z0-9]$ ]] || { echo 'error: invalid state bucket name' >&2; exit 64; }
[[ "${protected_evidence_uri}" =~ ^gs://[a-z0-9][a-z0-9._-]{1,61}[a-z0-9]/[^[:space:]]+$ ]] || { echo 'error: invalid evidence URI' >&2; exit 64; }
[[ "${protected_interface_uri}" =~ ^gs://[a-z0-9][a-z0-9._-]{1,61}[a-z0-9]/[^[:space:]]+$ ]] || { echo 'error: invalid interface URI' >&2; exit 64; }

work_dir="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/ia-tfapply.XXXXXX")"
chmod 700 "${work_dir}"
trap 'rm -rf "${work_dir}"' EXIT

plan_file="${work_dir}/tfplan"
plan_json="${work_dir}/tfplan.json"
checksum="${work_dir}/tfplan.sha256"
outputs="${work_dir}/outputs.json"
root_path="${repo_root}/${terraform_root}"
root_key="$(printf '%s' "${terraform_root}" | tr '/' '_')"
run_key="${GITHUB_RUN_ID:-manual}-${GITHUB_RUN_ATTEMPT:-1}-${GITHUB_SHA:-unknown}"
destination="${protected_evidence_uri}/${run_key}/${root_key}"

terraform -chdir="${root_path}" init -reconfigure -input=false -backend-config="bucket=${state_bucket}" -no-color >/dev/null
terraform -chdir="${root_path}" validate -no-color
terraform -chdir="${root_path}" plan -input=false -lock-timeout=5m -no-color -out="${plan_file}" -var-file="${tfvars_file}"
terraform -chdir="${root_path}" show -json "${plan_file}" >"${plan_json}"
"${repo_root}/policy/bin/evaluate.sh" "${plan_json}"
(cd "${work_dir}" && sha256sum tfplan >tfplan.sha256)

# Persist the exact policy-accepted plan before applying it. Evidence remains in
# protected GCS and is never uploaded as a public GitHub artifact.
gcloud storage cp --quiet "${plan_file}" "${destination}/tfplan"
gcloud storage cp --quiet "${plan_json}" "${destination}/tfplan.json"
gcloud storage cp --quiet "${checksum}" "${destination}/tfplan.sha256"

terraform -chdir="${root_path}" apply -input=false -lock-timeout=5m -no-color -auto-approve "${plan_file}"
terraform -chdir="${root_path}" output -json >"${outputs}"
gcloud storage cp --quiet "${outputs}" "${destination}/outputs.json"
gcloud storage cp --quiet "${outputs}" "${protected_interface_uri}/${root_key}.json"

echo "Applied the exact OPA-accepted plan for ${terraform_root}. Protected evidence: ${destination}"
