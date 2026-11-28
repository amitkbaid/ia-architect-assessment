#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
[[ $# -eq 5 ]] || {
  echo 'usage: execute-data-refresh.sh <request.yaml> <prod-database-output.json> <uat-database-output.json> <platform-gke-output.json> <cell-bundle.json>' >&2
  exit 64
}
request_file="$1"
prod_database_output="$2"
uat_database_output="$3"
platform_output="$4"
cell_bundle="$5"
request="$(ruby "${repo_root}/scripts/pipeline/validate-operation-request.rb" data-refresh "${request_file}")"
for tool in gcloud pg_dump pg_restore psql docker argocd kubectl jq openssl sha256sum; do
  command -v "${tool}" >/dev/null || { echo "error: ${tool} is required" >&2; exit 127; }
done
[[ "${MASKING_POSTGRES_IMAGE:-}" =~ @sha256:[0-9a-f]{64}$ ]] || { echo 'error: MASKING_POSTGRES_IMAGE must be pinned by digest' >&2; exit 64; }

prod_runtime="$(jq -cer '.runtime_interface.value // .runtime_interface' "${prod_database_output}")"
uat_runtime="$(jq -cer '.runtime_interface.value // .runtime_interface' "${uat_database_output}")"
customer="$(jq -er '.customer_id' <<<"${request}")"
database="$(jq -er '.database' <<<"${request}")"
source_project="$(jq -er '.source_project_id' <<<"${request}")"
target_project="$(jq -er '.target_project_id' <<<"${request}")"
source_host="$(jq -er '.source_host' <<<"${request}")"
target_host="$(jq -er '.target_host' <<<"${request}")"
[[ "${source_project}" == "$(jq -er '.project_id' <<<"${prod_runtime}")" ]] || { echo 'error: source project does not match protected prod Terraform output' >&2; exit 65; }
[[ "${target_project}" == "$(jq -er '.project_id' <<<"${uat_runtime}")" ]] || { echo 'error: target project does not match protected UAT Terraform output' >&2; exit 65; }
[[ "${source_host%.}" == "$(jq -er '.postgresql_primary_dns_name' <<<"${prod_runtime}" | sed 's/\.$//')" ]] || { echo 'error: source host does not match protected prod Terraform output' >&2; exit 65; }
[[ "${target_host%.}" == "$(jq -er '.postgresql_primary_dns_name' <<<"${uat_runtime}" | sed 's/\.$//')" ]] || { echo 'error: target host does not match protected UAT Terraform output' >&2; exit 65; }

uat_cluster="$(jq -er '.uat_cluster_name' <<<"${request}")"
uat_registration="$(jq -cer --arg id "${uat_cluster}" '.[$id] | (.cluster_registration.value // .cluster_registration)' "${cell_bundle}")"
[[ "$(jq -er '.environment' <<<"${uat_registration}")" == 'uat' ]] || { echo 'error: requested target cluster is not UAT' >&2; exit 65; }
[[ "$(jq -er '.project_id' <<<"${uat_registration}")" == "${target_project}" ]] || { echo 'error: UAT cluster project does not match protected interface' >&2; exit 65; }
[[ "$(jq -er '.region' <<<"${uat_registration}")" == "$(jq -er '.uat_cluster_region' <<<"${request}")" ]] || { echo 'error: UAT cluster region does not match protected interface' >&2; exit 65; }

declared_application="$(jq -er '.uat_application' <<<"${request}")"
mapfile -t applications < <("${repo_root}/scripts/pipeline/derive-customer-applications.sh" uat "${uat_cluster}" "${customer}" "${repo_root}")
printf '%s\n' "${applications[@]}" | grep -Fxq "${declared_application}" || { echo 'error: declared UAT application is not in the authoritative customer placement' >&2; exit 65; }

work_dir="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/data-refresh.XXXXXX")"
platform_kubeconfig="${work_dir}/platform-kubeconfig"
uat_kubeconfig="${work_dir}/uat-kubeconfig"
container="mask-$(jq -r '.request_id' <<<"${request}")-${GITHUB_RUN_ID:-local}"
restore_complete=0
cleanup() {
  if [[ "${restore_complete}" == '1' ]]; then
    for application in "${applications[@]}"; do
      KUBECONFIG="${platform_kubeconfig}" argocd app set "${application}" --core --kube-context "${platform_context}" --sync-policy automated --auto-prune --self-heal >/dev/null 2>&1 || true
    done
  fi
  docker rm -f "${container}" >/dev/null 2>&1 || true
  rm -rf -- "${work_dir}"
}
trap cleanup EXIT

transfer_uri="$(jq -er '.transfer_uri' <<<"${request}")"
completion_uri="${transfer_uri}/$(jq -er '.request_id' <<<"${request}").complete.json"
request_digest="$(sha256sum "${request_file}" | awk '{print $1}')"
if gcloud storage ls "${completion_uri}" >/dev/null 2>&1; then
  gcloud storage cp --quiet "${completion_uri}" "${work_dir}/existing-completion.json"
  existing_digest="$(jq -er '.request_digest' "${work_dir}/existing-completion.json")"
  [[ "${existing_digest}" == "${request_digest}" ]] || { echo 'error: request_id was already completed with different content; use a new request_id' >&2; exit 65; }
  echo "Refresh request already completed with the same content: ${completion_uri}"
  exit 0
fi

source_password="$(gcloud secrets versions access latest --project="${source_project}" --secret="$(jq -er '.source_password_secret' <<<"${request}")")"
target_password="$(gcloud secrets versions access latest --project="${target_project}" --secret="$(jq -er '.target_password_secret' <<<"${request}")")"
mask_password="$(openssl rand -hex 24)"
PGPASSWORD="${source_password}" pg_dump --host="${source_host}" --username="${customer}_owner" --dbname="${database}" --format=custom --file="${work_dir}/source.dump"
docker run -d --rm --name "${container}" -e POSTGRES_PASSWORD="${mask_password}" "${MASKING_POSTGRES_IMAGE}" >/dev/null
for _ in $(seq 1 60); do docker exec "${container}" pg_isready -U postgres >/dev/null 2>&1 && break; sleep 2; done
docker exec "${container}" pg_isready -U postgres >/dev/null
docker exec "${container}" createdb -U postgres "${database}"
docker cp "${work_dir}/source.dump" "${container}:/tmp/source.dump"
docker exec "${container}" pg_restore -U postgres -d "${database}" --no-owner /tmp/source.dump
docker cp "${repo_root}/$(jq -er '.masking_sql' <<<"${request}")" "${container}:/tmp/mask.sql"
docker cp "${repo_root}/$(jq -er '.masking_assertion_sql' <<<"${request}")" "${container}:/tmp/assert.sql"
docker exec "${container}" psql -v ON_ERROR_STOP=1 -U postgres -d "${database}" -f /tmp/mask.sql
docker exec "${container}" psql -v ON_ERROR_STOP=1 -U postgres -d "${database}" -f /tmp/assert.sql
docker exec "${container}" pg_dump -U postgres -d "${database}" --format=custom --file=/tmp/masked.dump
docker cp "${container}:/tmp/masked.dump" "${work_dir}/masked.dump"
gcloud storage cp --quiet "${work_dir}/masked.dump" "${transfer_uri}/$(jq -er '.request_id' <<<"${request}").dump"

platform_registration="$(jq -cer '.cluster_registration.value // .cluster_registration' "${platform_output}")"
KUBECONFIG="${platform_kubeconfig}" gcloud container clusters get-credentials "$(jq -er '.name' <<<"${platform_registration}")" --project="$(jq -er '.project_id' <<<"${platform_registration}")" --region="$(jq -er '.region' <<<"${platform_registration}")"
platform_context="$(KUBECONFIG="${platform_kubeconfig}" kubectl config current-context)"
for application in "${applications[@]}"; do
  KUBECONFIG="${platform_kubeconfig}" argocd app get "${application}" --core --kube-context "${platform_context}" >/dev/null
done
KUBECONFIG="${uat_kubeconfig}" gcloud container clusters get-credentials "${uat_cluster}" --project="${target_project}" --region="$(jq -er '.region' <<<"${uat_registration}")"
uat_context="$(KUBECONFIG="${uat_kubeconfig}" kubectl config current-context)"

for application in "${applications[@]}"; do
  KUBECONFIG="${platform_kubeconfig}" argocd app set "${application}" --core --kube-context "${platform_context}" --sync-policy none
done
KUBECONFIG="${uat_kubeconfig}" kubectl --context "${uat_context}" --namespace="${customer}" scale deployment --all --replicas=0
PGPASSWORD="${target_password}" pg_restore --clean --if-exists --no-owner --host="${target_host}" --username="${customer}_owner" --dbname="${database}" "${work_dir}/masked.dump"
restore_complete=1
for application in "${applications[@]}"; do
  KUBECONFIG="${platform_kubeconfig}" argocd app set "${application}" --core --kube-context "${platform_context}" --sync-policy automated --auto-prune --self-heal
  KUBECONFIG="${platform_kubeconfig}" argocd app sync "${application}" --core --kube-context "${platform_context}" --prune
  KUBECONFIG="${platform_kubeconfig}" argocd app wait "${application}" --core --kube-context "${platform_context}" --sync --health --timeout 600
done
jq -n --arg request_id "$(jq -er '.request_id' <<<"${request}")" --arg request_digest "${request_digest}" --arg revision "${GITHUB_SHA:-local}" \
  '{request_id: $request_id, request_digest: $request_digest, source_revision: $revision, status: "complete"}' >"${work_dir}/complete.json"
gcloud storage cp --quiet "${work_dir}/complete.json" "${completion_uri}"
echo "Masked same-customer refresh ${customer}: prod -> uat completed and verified."
