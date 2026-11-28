#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $0 <terraform-plan.json>" >&2
  exit 64
fi

if ! command -v opa >/dev/null 2>&1; then
  echo "error: opa is required on PATH" >&2
  exit 127
fi

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
policy_dir="$(cd -- "${script_dir}/.." && pwd)"
plan_file="$1"

if [[ ! -f "${plan_file}" ]]; then
  echo "error: plan JSON not found: ${plan_file}" >&2
  exit 66
fi

echo "Terraform policy violations:"
opa eval \
  --data "${policy_dir}/guardrails.rego" \
  --input "${plan_file}" \
  --format pretty \
  'data.terraform.guardrails.deny'

# The element query is defined only when at least one violation exists.
# --fail-defined therefore exits non-zero for every non-empty deny set while
# an undefined result (the allow case) exits zero.
opa eval \
  --fail-defined \
  --data "${policy_dir}/guardrails.rego" \
  --input "${plan_file}" \
  --format pretty \
  'data.terraform.guardrails.deny[_]' >/dev/null
