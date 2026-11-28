#!/usr/bin/env bash
set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"
cd "${repo_root}"

if require_or_skip packer; then
  :
else
  status=$?
  [[ ${status} -eq 2 ]] && exit 0
  exit "${status}"
fi

packer init packer/postgresql
packer fmt -check packer/postgresql
packer validate \
  -syntax-only \
  -var-file=packer/postgresql/example.pkrvars.hcl \
  packer/postgresql

echo 'Packer initialization, formatting, and syntax-only validation passed.'
