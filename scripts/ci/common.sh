#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
strict_tools="${CI_STRICT_TOOLS:-0}"

section() {
  printf '\n==> %s\n' "$1"
}

require_or_skip() {
  local tool="$1"
  if command -v "${tool}" >/dev/null 2>&1; then
    return 0
  fi
  if [[ "${strict_tools}" == "1" ]]; then
    printf 'error: required tool is not installed: %s\n' "${tool}" >&2
    return 1
  fi
  printf 'SKIP: %s is not installed; this check is required in strict CI.\n' "${tool}"
  return 2
}

