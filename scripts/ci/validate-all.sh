#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${repo_root}"

run() {
  printf '\n==> %s\n' "$1"
  shift
  "$@"
}

run 'Public repository safety' scripts/ci/check-public-safety.sh
run 'Protected pipeline contracts' scripts/ci/validate-pipeline.sh
run 'Shell syntax and lint' scripts/ci/validate-shell.sh
if python3 -c 'import yaml' >/dev/null 2>&1; then
  run 'YAML and JSON parsing' python3 scripts/ci/validate-files.py
elif [[ "${CI_STRICT_TOOLS:-0}" == "1" ]]; then
  echo 'error: PyYAML is required in strict CI' >&2
  exit 1
elif command -v ruby >/dev/null 2>&1; then
  run 'YAML parsing fallback' ruby scripts/ci/validate-yaml-ruby.rb
  while IFS= read -r file; do
    python3 -m json.tool "${file}" >/dev/null
  done < <(find . -type f -name '*.json' \
    ! -path './.git/*' ! -path '*/.terraform/*' ! -path '*/.collections/*' | sort)
  echo 'JSON parsing passed.'
else
  echo 'SKIP: PyYAML is not installed; YAML parsing is required in strict CI.'
  while IFS= read -r file; do
    python3 -m json.tool "${file}" >/dev/null
  done < <(find . -type f -name '*.json' \
    ! -path './.git/*' ! -path '*/.terraform/*' ! -path '*/.collections/*' | sort)
  echo 'JSON parsing passed.'
fi
run 'Terraform formatting and validation' scripts/ci/validate-terraform.sh
run 'Ansible syntax and lint' scripts/ci/validate-ansible.sh
run 'Packer syntax' scripts/ci/validate-packer.sh

if command -v helm >/dev/null 2>&1; then
  run 'Helm contract' bash helm/verify.sh
elif [[ "${CI_STRICT_TOOLS:-0}" == "1" ]]; then
  echo 'error: helm is required in strict CI' >&2
  exit 1
else
  echo 'SKIP: helm is not installed; bash helm/verify.sh is required in strict CI.'
fi

run 'OPA policy' scripts/ci/validate-policy.sh
run 'GitOps rendering' scripts/ci/validate-gitops.sh

echo 'All available repository validation checks passed.'
