#!/usr/bin/env bash
set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"
cd "${repo_root}"

if require_or_skip terraform; then
  :
else
  status=$?
  [[ ${status} -eq 2 ]] && exit 0
  exit "${status}"
fi

terraform fmt -check -recursive terraform examples/terraform

if [[ "${CI_TERRAFORM_VALIDATE:-0}" != "1" ]]; then
  echo 'SKIP: provider-backed terraform validate; set CI_TERRAFORM_VALIDATE=1 to run it.'
  exit 0
fi

plugin_cache="${TF_PLUGIN_CACHE_DIR:-${TMPDIR:-/tmp}/ia-terraform-plugin-cache}"
mkdir -p "${plugin_cache}"
export TF_PLUGIN_CACHE_DIR="${plugin_cache}"

validation_root="$(mktemp -d "${TMPDIR:-/tmp}/ia-terraform-validate.XXXXXX")"
targets_file="${validation_root}/targets"
trap 'rm -rf "${validation_root}"' EXIT

# Materialize the complete repository-owned target set before the first init.
# The explicit prune prevents a cache left by another command from being
# mistaken for source, and a per-target TF_DATA_DIR keeps this validation from
# creating new .terraform directories in the worktree.
find terraform/modules terraform/roots \
  -type d -name .terraform -prune -o \
  -type f -name '*.tf' -print \
  | sed 's#/[^/]*$##' \
  | sort -u >"${targets_file}"

target_count="$(wc -l <"${targets_file}" | tr -d '[:space:]')"
if [[ "${target_count}" -eq 0 ]]; then
  echo 'error: no repository Terraform configurations were discovered' >&2
  exit 1
fi

count=0
while IFS= read -r directory; do
  printf 'Validating %s\n' "${directory}"
  data_dir="${validation_root}/data-${count}"
  TF_DATA_DIR="${data_dir}" terraform -chdir="${directory}" init \
    -backend=false \
    -input=false \
    -lockfile=readonly \
    -no-color >/dev/null
  TF_DATA_DIR="${data_dir}" terraform -chdir="${directory}" validate -no-color
  count=$((count + 1))
done <"${targets_file}"

printf 'Terraform formatting and %d offline configurations passed.\n' "${count}"
