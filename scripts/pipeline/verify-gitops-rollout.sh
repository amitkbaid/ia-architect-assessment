#!/usr/bin/env bash
set -euo pipefail

[[ $# -eq 3 ]] || { echo 'usage: verify-gitops-rollout.sh <platform-gke-output.json> <cell-bundle.json> <source-revision>' >&2; exit 64; }
platform_output="$1"
cell_bundle="$2"
source_revision="$3"
[[ "${source_revision}" =~ ^[0-9a-f]{40}$ ]] || { echo 'error: source revision must be a full commit SHA' >&2; exit 64; }
for tool in argocd curl gcloud jq kubectl; do command -v "${tool}" >/dev/null || { echo "error: ${tool} is required" >&2; exit 127; }; done

registration="$(jq -cer '.cluster_registration.value // .cluster_registration' "${platform_output}")"
gcloud container clusters get-credentials "$(jq -er '.name' <<<"${registration}")" \
  --project="$(jq -er '.project_id' <<<"${registration}")" --region="$(jq -er '.region' <<<"${registration}")"
platform_context="$(kubectl config current-context)"

mapfile -t apps < <(argocd app list --core --output name)
[[ "${#apps[@]}" -gt 0 ]] || { echo 'error: Argo CD has no applications to verify' >&2; exit 65; }
for app in "${apps[@]}"; do
  argocd app wait "${app}" --core --sync --health --timeout 900
done

root_revision="$(kubectl --context "${platform_context}" get application platform-root -n argocd -o jsonpath='{.status.sync.revision}')"
[[ "${root_revision}" == "${source_revision}" ]] || { echo "error: platform-root reconciled ${root_revision}, expected ${source_revision}" >&2; exit 65; }

runservices="$(kubectl --context "${platform_context}" get runservices.run.cnrm.cloud.google.com -A -o json)"
jq -e 'all(.items[]; any(.status.conditions[]?; .type == "Ready" and .status == "True"))' <<<"${runservices}" >/dev/null
while IFS=$'\t' read -r project location name desired_traffic; do
  service="$(gcloud run services describe "${name}" --project="${project}" --region="${location}" --format=json)"
  jq -e '.status.conditions | any(.type == "Ready" and .state == "CONDITION_SUCCEEDED")' <<<"${service}" >/dev/null
  jq -e --argjson desired "${desired_traffic}" '
    .status.trafficStatuses as $actual
    | ($actual | length) > 0
    and all($desired[]; . as $want | any($actual[];
      .revision == $want.revision and
      (.percent // 0) == ($want.percent // 0) and
      (.tag // "") == ($want.tag // "")))
  ' <<<"${service}" >/dev/null
done < <(jq -r '.items[] | [.metadata.annotations["cnrm.cloud.google.com/project-id"], .spec.location, .metadata.name, (.spec.traffic | tojson)] | @tsv' <<<"${runservices}")

url_maps="$(kubectl --context "${platform_context}" get computeurlmaps.compute.cnrm.cloud.google.com -A -o json)"
mapfile -t customer_hosts < <(jq -r '[.items[].spec.hostRule[]?.hosts[]?] | unique[] | select(. != "*")' <<<"${url_maps}")
[[ "${#customer_hosts[@]}" -gt 0 ]] || { echo 'error: no customer host routes were published by Config Connector' >&2; exit 65; }
for host in "${customer_hosts[@]}"; do
  product="$(cut -d. -f2 <<<"${host}")"
  [[ "${product}" =~ ^[a-z][a-z0-9-]{2,31}$ ]] || { echo "error: cannot derive product from customer host ${host}" >&2; exit 65; }
  smoke_path="${ROLLOUT_SMOKE_PATH:-/${product}/api/health}"
  [[ "${smoke_path}" == /* ]] || { echo 'error: ROLLOUT_SMOKE_PATH must be an absolute URL path' >&2; exit 64; }
  curl --fail --show-error --silent --location --retry 5 --retry-all-errors --max-time 30 \
    "https://${host}${smoke_path}" >/dev/null
done

jq -c 'to_entries[].value | (.cluster_registration.value // .cluster_registration)' "${cell_bundle}" | while IFS= read -r cell; do
  gcloud container clusters get-credentials "$(jq -er '.name' <<<"${cell}")" --project="$(jq -er '.project_id' <<<"${cell}")" --region="$(jq -er '.region' <<<"${cell}")"
  context="$(kubectl config current-context)"
  kubectl --context "${context}" wait --for=condition=Available deployment --all --all-namespaces --timeout=900s
  kubectl --context "${context}" get pods --all-namespaces -o json | jq -e 'all(.items[]; all(.status.containerStatuses[]?; .ready == true))' >/dev/null
done

echo "Argo CD, GKE workloads, Config Connector Cloud Run resources, revisions, traffic, and public frontend-to-backend request paths verified at ${source_revision}."
