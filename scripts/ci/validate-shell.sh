#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${repo_root}"

count=0
while IFS= read -r file; do
  bash -n "${file}"
  count=$((count + 1))
done < <(find . -type f -name '*.sh' \
  ! -path './.git/*' ! -path '*/.terraform/*' ! -path '*/.collections/*' | sort)

if command -v shellcheck >/dev/null 2>&1; then
  while IFS= read -r file; do
    shellcheck "${file}"
  done < <(find . -type f -name '*.sh' \
    ! -path './.git/*' ! -path '*/.terraform/*' ! -path '*/.collections/*' | sort)
else
  echo 'SKIP: shellcheck is not installed; Bash syntax was still checked.'
fi

printf 'Validated %d shell scripts.\n' "${count}"
