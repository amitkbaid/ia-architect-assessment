#!/usr/bin/env bash
set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/common.sh"
cd "${repo_root}"

if require_or_skip kustomize; then
  :
else
  status=$?
  [[ ${status} -eq 2 ]] && exit 0
  exit "${status}"
fi

render_dir="$(mktemp -d "${TMPDIR:-/tmp}/ia-gitops-render.XXXXXX")"
trap 'rm -rf "${render_dir}"' EXIT

count=0
while IFS= read -r file; do
  directory="$(dirname -- "${file}")"
  output_name="$(printf '%s' "${directory}" | tr '/ ' '__')"
  kustomize build "${directory}" >"${render_dir}/${output_name}.yaml"
  count=$((count + 1))
done < <(find gitops -type f -name kustomization.yaml -print | sort)

printf 'Rendered %d GitOps Kustomizations without cluster or GCP access.\n' "${count}"

chart_count=0
while IFS= read -r chart_file; do
  chart_dir="$(dirname -- "${chart_file}")"
  if ! command -v helm >/dev/null 2>&1; then
    if [[ "${strict_tools}" == "1" ]]; then
      echo 'error: helm is required to validate GitOps-owned charts' >&2
      exit 127
    fi
    echo 'SKIP: helm is not installed; GitOps-owned chart validation is required in strict CI.'
    break
  fi
  release_name="ci-$(basename -- "${chart_dir}" | tr '_' '-')"
  helm lint "${chart_dir}"
  helm template "${release_name}" "${chart_dir}" >"${render_dir}/${release_name}.yaml"
  chart_count=$((chart_count + 1))
done < <(find gitops -type f -name Chart.yaml -print | sort)

printf 'Validated %d GitOps-owned Helm charts.\n' "${chart_count}"

bash gitops/verify.sh
