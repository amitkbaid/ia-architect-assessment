#!/usr/bin/env bash
set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"
cd "${repo_root}"

if require_or_skip opa; then
  :
else
  status=$?
  [[ ${status} -eq 2 ]] && exit 0
  exit "${status}"
fi

opa test policy/guardrails.rego policy/guardrails_test.rego --verbose
policy/bin/evaluate.sh policy/fixtures/allow.json

if policy/bin/evaluate.sh policy/fixtures/deny.json; then
  echo 'error: deny fixture unexpectedly passed policy evaluation' >&2
  exit 1
fi

if policy/bin/evaluate.sh policy/fixtures/unknown.json; then
  echo 'error: unknown-value fixture unexpectedly passed fail-closed evaluation' >&2
  exit 1
fi

echo 'OPA tests and allow/deny/unknown evaluator behavior passed.'
