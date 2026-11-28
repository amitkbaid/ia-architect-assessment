#!/usr/bin/env bash
set -euo pipefail

[[ $# -ge 3 && $# -le 4 ]] || {
  echo 'usage: derive-customer-applications.sh <environment> <cluster-id> <customer-id> [repo-root]' >&2
  exit 64
}
environment="$1"
cluster="$2"
customer="$3"
repo_root="${4:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)}"
[[ "${environment}" =~ ^(dev|stage|uat|prod)$ ]] || { echo 'error: invalid environment' >&2; exit 64; }
[[ "${cluster}" =~ ^[a-z][a-z0-9-]{2,62}$ && "${customer}" =~ ^[a-z][a-z0-9-]{2,31}$ ]] || { echo 'error: invalid cluster or customer identifier' >&2; exit 64; }

found=0
while IFS= read -r product_file; do
  [[ -n "${product_file}" ]] || continue
  product="$(basename "${product_file}" .yaml)"
  [[ "${product}" =~ ^[a-z][a-z0-9-]{2,31}$ ]] || { echo "error: invalid product filename ${product_file}" >&2; exit 65; }
  printf '%s-%s\n' "${customer}" "${product}"
  found=1
done < <(find "${repo_root}/gitops/environments/${environment}" -type f \
  -path "*/clusters/${cluster}/customers/${customer}/products/*.yaml" | sort)
[[ "${found}" == '1' ]] || { echo 'error: no matching customer product applications found' >&2; exit 65; }
