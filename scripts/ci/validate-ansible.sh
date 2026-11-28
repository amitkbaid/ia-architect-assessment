#!/usr/bin/env bash
set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"
cd "${repo_root}"

if require_or_skip ansible-playbook; then
  :
else
  status=$?
  [[ ${status} -eq 2 ]] && exit 0
  exit "${status}"
fi

export ANSIBLE_CONFIG="${repo_root}/ansible/ansible.cfg"
export ANSIBLE_COLLECTIONS_PATH="${repo_root}/ansible/.collections"

count=0
while IFS= read -r playbook; do
  ansible-playbook \
    -i ansible/inventories/synthetic/hosts.yml \
    "${playbook}" \
    --syntax-check
  count=$((count + 1))
done < <(find ansible/playbooks -type f -name '*.yml' | sort)

if command -v ansible-lint >/dev/null 2>&1; then
  ansible-lint ansible
else
  echo 'SKIP: ansible-lint is not installed; playbook syntax checks passed.'
fi

printf 'Validated %d Ansible playbooks.\n' "${count}"
