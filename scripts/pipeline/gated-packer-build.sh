#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"

if [[ $# -ne 2 ]]; then
  echo 'usage: gated-packer-build.sh <protected-pkrvars-file> <protected-manifest-gcs-uri>' >&2
  exit 64
fi

pkrvars_file="$1"
manifest_uri="${2%/}"
[[ -f "${pkrvars_file}" ]] || { echo 'error: protected Packer variables file not found' >&2; exit 66; }
[[ "${manifest_uri}" =~ ^gs://[a-z0-9][a-z0-9._-]{1,61}[a-z0-9]/[^[:space:]]+$ ]] || {
  echo 'error: manifest destination must be a non-root gs:// URI' >&2
  exit 64
}

for tool in packer ansible-playbook jq gcloud sha256sum; do
  command -v "${tool}" >/dev/null 2>&1 || {
    printf 'error: required tool not found: %s\n' "${tool}" >&2
    exit 127
  }
done

work_dir="${repo_root}/packer/postgresql"
manifest="${work_dir}/packer-manifest.json"
checksum="${work_dir}/packer-manifest.json.sha256"
reference_file="${work_dir}/image-self-link.txt"
trap 'rm -f "${manifest}" "${checksum}" "${reference_file}"' EXIT

source_commit="${GITHUB_SHA:?GITHUB_SHA is required for an immutable build}"
[[ "${source_commit}" =~ ^[0-9a-f]{40}$ ]] || { echo 'error: GITHUB_SHA must be a full commit SHA' >&2; exit 64; }
content_version="v$(date -u +%Y%m%d)-${GITHUB_RUN_NUMBER:?GITHUB_RUN_NUMBER is required}-${GITHUB_RUN_ATTEMPT:-1}"
build_id="gh-${GITHUB_RUN_ID:?GITHUB_RUN_ID is required}"
[[ "${build_id}" =~ ^[a-z0-9][a-z0-9-]{0,31}$ ]] || { echo 'error: derived build ID is invalid' >&2; exit 64; }

packer init "${work_dir}"
packer fmt -check "${work_dir}"
packer validate -syntax-only -var-file="${pkrvars_file}" \
  -var="source_commit=${source_commit}" -var="content_version=${content_version}" -var="build_id=${build_id}" "${work_dir}"

(
  cd "${work_dir}"
  packer build -var-file="${pkrvars_file}" \
    -var="source_commit=${source_commit}" -var="content_version=${content_version}" -var="build_id=${build_id}" .
)

"${work_dir}/scripts/read-image-reference.sh" "${manifest}" >"${reference_file}"
(
  cd "${work_dir}"
  sha256sum packer-manifest.json >packer-manifest.json.sha256
)

run_id="${GITHUB_RUN_ID:-manual}-$(date -u +%Y%m%dT%H%M%SZ)"
destination="${manifest_uri}/${run_id}"
gcloud storage cp --quiet "${manifest}" "${destination}/packer-manifest.json"
gcloud storage cp --quiet "${checksum}" "${destination}/packer-manifest.json.sha256"
gcloud storage cp --quiet "${reference_file}" "${destination}/image-self-link.txt"

image_self_link="$(<"${reference_file}")"
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  printf 'image_self_link=%s\nmanifest_uri=%s\n' "${image_self_link}" "${destination}" >>"${GITHUB_OUTPUT}"
fi

echo "Image build completed. Protected manifest prefix: ${destination}"
echo 'Terraform must consume only custom_data.image_self_link from this manifest.'
