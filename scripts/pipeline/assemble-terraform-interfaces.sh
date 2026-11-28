#!/usr/bin/env bash
set -euo pipefail

[[ $# -eq 3 ]] || { echo 'usage: assemble-terraform-interfaces.sh <interface-gcs-uri> <work-dir> <cell-bundle.json>' >&2; exit 64; }
uri="${1%/}"
work_dir="$2"
cell_bundle="$3"
mkdir -p "${work_dir}"

download() {
  local root="$1" destination="$2"
  local key
  key="$(printf '%s' "${root}" | tr '/' '_')"
  gcloud storage cp --quiet "${uri}/${key}.json" "${destination}"
  jq -e 'type == "object" and length > 0' "${destination}" >/dev/null
}

download terraform/roots/platform/foundation "${work_dir}/foundation.json"
download terraform/roots/platform/gke "${work_dir}/platform-gke.json"

printf '{}\n' >"${cell_bundle}"
for root in \
  terraform/roots/environments/dev/cells/cell-01 \
  terraform/roots/environments/stage/cells/cell-01 \
  terraform/roots/environments/uat/cells/cell-01 \
  terraform/roots/environments/uat/cells/cell-02 \
  terraform/roots/environments/prod/cells/cell-01 \
  terraform/roots/environments/prod/cells/cell-02 \
  terraform/roots/environments/prod/cells/cell-03 \
  terraform/roots/environments/prod/cells/cell-04 \
  terraform/roots/environments/prod/cells/cell-05 \
  terraform/roots/environments/prod/cells/cell-06 \
  terraform/roots/environments/prod/cells/cell-07 \
  terraform/roots/environments/prod/cells/cell-08; do
  file="${work_dir}/$(printf '%s' "${root}" | tr '/' '_').json"
  download "${root}" "${file}"
  cluster_id="$(jq -er '.cluster_registration.value.cluster_id // .cluster_registration.cluster_id' "${file}")"
  jq --arg id "${cluster_id}" --slurpfile value "${file}" '. + {($id): $value[0]}' "${cell_bundle}" >"${cell_bundle}.next"
  mv "${cell_bundle}.next" "${cell_bundle}"
done

jq -e 'length == 12' "${cell_bundle}" >/dev/null
echo 'Terraform platform and 12-cell interface bundle assembled from protected outputs.'
