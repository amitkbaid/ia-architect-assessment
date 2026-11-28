#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${repo_root}"

bad_paths="$(
  find . -type f \( \
    -name '*.tfstate' -o -name '*.tfstate.*' -o \
    -name '*.tfplan' -o -name 'tfplan' -o -name 'tfplan.json' -o \
    -name 'packer-manifest.json' -o -name 'packer-manifest.json.sha256' -o \
    -name '*kubeconfig*' -o -name 'application_default_credentials.json' -o \
    -name 'gha-creds-*.json' -o \
    -name '*.pem' -o -name '*.key' -o -name '*.p12' -o -name '*.pfx' -o \
    -name '*.tfvars' -o -name '*.pkrvars.hcl' \
  \) \
    ! -path './packer/postgresql/examples/packer-manifest.example.json' \
    ! -name '*.tfvars.example' \
    ! -path './packer/postgresql/example.pkrvars.hcl' \
    -print
)"
if [[ -n "${bad_paths}" ]]; then
  printf 'error: generated, credential, plan, state, or real manifest files are present:\n%s\n' "${bad_paths}" >&2
  exit 1
fi

if rg -n --hidden \
  --glob '!scripts/ci/check-public-safety.sh' \
  --glob '!docs/prompt-log.md' \
  --glob '!.git/**' \
  '(BEGIN (RSA|OPENSSH|EC|DSA) PRIVATE KEY|AIza[0-9A-Za-z_-]{30,}|gh[pousr]_[0-9A-Za-z]{30,})' .; then
  echo 'error: possible credential material found' >&2
  exit 1
fi

required_ignores=(
  '**/.terraform/**'
  '*.tfstate'
  '*.tfplan'
  'tfplan.json'
  '*.tfvars'
  '**/packer-manifest.json'
  '*.pkrvars.hcl'
  '*kubeconfig*'
  'gha-creds-*.json'
)
for pattern in "${required_ignores[@]}"; do
  if ! grep -Fqx "${pattern}" .gitignore; then
    printf 'error: .gitignore is missing required pattern: %s\n' "${pattern}" >&2
    exit 1
  fi
done

if [[ ! -s docs/prompt-log.md ]]; then
  echo 'error: docs/prompt-log.md is missing or empty' >&2
  exit 1
fi

if rg -n --glob '*.yml' --glob '*.yaml' 'terraform[[:space:]]+apply|upload-artifact' .github/workflows; then
  echo 'error: cloud apply or public GitHub artifact upload is forbidden in repository workflows' >&2
  exit 1
fi

if rg -n --glob '*.yml' --glob '*.yaml' 'uses:[[:space:]]+[^[:space:]]+@(main|master|v[0-9]+)[[:space:]]*(#.*)?$' .github/workflows; then
  echo 'error: GitHub Actions must use a full commit SHA or an exact semantic version' >&2
  exit 1
fi

echo 'Public-artifact and credential safety checks passed.'
