#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
chart="${repo_root}/helm/charts/product-backend"
layers="${repo_root}/helm/examples/product-a"

helm dependency build --skip-refresh "${chart}"

render_customer() {
  local customer="$1"
  local version="$2"
  local theme="$3"
  local output
  output="$(mktemp)"
  trap 'rm -f "${output}"' RETURN

  local value_args=(
    -f "${layers}/product.yaml"
    -f "${layers}/environment-prod.yaml"
    -f "${layers}/ring-01.yaml"
    -f "${layers}/cell-01.yaml"
    -f "${layers}/${customer}-product-a.yaml"
  )

  helm lint "${chart}" \
    --namespace "${customer}" \
    "${value_args[@]}"

  helm template "${customer}-product-a" "${chart}" \
    --namespace "${customer}" \
    "${value_args[@]}" >"${output}"

  grep -q "platform.example.com/capacity-class: \"application\"" "${output}"
  grep -q "platform.example.com/customer: \"${customer}\"" "${output}"
  grep -q "app.kubernetes.io/version: \"${version}\"" "${output}"
  grep -q "CUSTOMER_THEME: \"${theme}\"" "${output}"
  grep -A4 '^kind: Service$' "${output}" | grep -q "^  name: ${customer}-product-a$"
  grep -A5 '^kind: Service$' "${output}" | grep -q "^  namespace: ${customer}$"
  if grep -q "name: ${customer}-product-a-product-backend" "${output}"; then
    echo "legacy chart-suffixed workload name found in ${customer} render" >&2
    return 1
  fi
  grep -Eq 'image: ".+@sha256:[a-f0-9]{64}"' "${output}"
  if grep -Eq 'image: ".+:[^/@]+@sha256:' "${output}"; then
    echo "mutable image tag found in ${customer} render" >&2
    return 1
  fi
}

render_customer customer201 4.2.0 cobalt
render_customer customer202 4.1.3 graphite

if helm lint "${chart}" --namespace customer000 --set unexpectedValue=true >/dev/null 2>&1; then
  echo "schema accepted an unexpected top-level value" >&2
  exit 1
fi

if helm lint "${chart}" --namespace customer000 --set image.digest=latest >/dev/null 2>&1; then
  echo "schema accepted a mutable image reference" >&2
  exit 1
fi

if helm template wrong-release "${chart}" --namespace customer000 >/dev/null 2>&1; then
  echo "chart accepted a release name that differs from <customer>-<product>" >&2
  exit 1
fi

echo "Helm lint, schema validation, and rendering passed for customer201 and customer202."
