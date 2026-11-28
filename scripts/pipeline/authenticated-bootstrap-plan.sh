#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
root_path="${repo_root}/terraform/roots/bootstrap"
[[ $# -eq 1 && -f "$1" ]] || { echo 'usage: authenticated-bootstrap-plan.sh <bootstrap-tfvars>' >&2; exit 64; }
for tool in terraform opa sha256sum; do command -v "${tool}" >/dev/null || { echo "error: ${tool} is required" >&2; exit 127; }; done

work_dir="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/ia-bootstrap-plan.XXXXXX")"
trap 'rm -rf -- "${work_dir}"' EXIT
export TF_DATA_DIR="${work_dir}/terraform-data"
terraform -chdir="${root_path}" init -backend=false -input=false -no-color >/dev/null
terraform -chdir="${root_path}" validate -no-color
terraform -chdir="${root_path}" plan -input=false -no-color \
  -state="${work_dir}/terraform.tfstate" -out="${work_dir}/tfplan" -var-file="$1" >/dev/null
terraform -chdir="${root_path}" show -json "${work_dir}/tfplan" >"${work_dir}/tfplan.json"
"${repo_root}/policy/bin/evaluate.sh" "${work_dir}/tfplan.json"
(cd "${work_dir}" && sha256sum tfplan >tfplan.sha256)
echo 'OPA accepted the credentialed first-bootstrap Terraform plan. The ephemeral plan was not uploaded because the protected state/evidence bucket does not exist yet.'
