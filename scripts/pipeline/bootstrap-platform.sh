#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly argocd_chart_version="7.8.13"
readonly argocd_app_version="v2.13.3"
readonly config_connector_version="1.129.0"

if [[ $# -ne 6 ]]; then
  echo 'usage: bootstrap-platform.sh <foundation-output.json> <platform-gke-output.json> <cell-outputs.json> <edge-input.json> <gitops-repository-url> <source-revision>' >&2
  exit 64
fi

foundation_output="$1"
platform_gke_output="$2"
cell_outputs="$3"
edge_input="$4"
gitops_repository_url="$5"
source_revision="$6"

for command_name in argocd gcloud helm jq kubectl ruby tar; do
  command -v "${command_name}" >/dev/null 2>&1 || { echo "error: ${command_name} is required" >&2; exit 127; }
done
for input_file in "${foundation_output}" "${platform_gke_output}" "${cell_outputs}" "${edge_input}"; do
  [[ -f "${input_file}" ]] || { echo "error: missing protected input ${input_file}" >&2; exit 66; }
done
ruby "${repo_root}/scripts/pipeline/validate-edge-input.rb" phase-one "${edge_input}"
[[ "${gitops_repository_url}" =~ ^https:// ]] || { echo 'error: GitOps repository URL must use HTTPS' >&2; exit 64; }
[[ "${source_revision}" =~ ^[0-9a-f]{40}$ ]] || { echo 'error: source revision must be a full protected commit SHA' >&2; exit 64; }
[[ -n "${KUBECONFIG:-}" ]] || { echo 'error: KUBECONFIG must be a job-scoped path' >&2; exit 64; }
[[ "${KUBECONFIG}" == "${RUNNER_TEMP:-/nonexistent}"/* ]] || { echo 'error: KUBECONFIG must be under RUNNER_TEMP' >&2; exit 64; }

argocd version --client --short 2>/dev/null | grep -F "${argocd_app_version}" >/dev/null || {
  echo "error: runner must provide pinned Argo CD CLI ${argocd_app_version}" >&2
  exit 65
}

work_dir="$(mktemp -d "${RUNNER_TEMP}/platform-bootstrap/work.XXXXXX")"
cleanup() {
  rm -rf -- "${work_dir}" "${KUBECONFIG}"
}
trap cleanup EXIT
umask 077
touch "${KUBECONFIG}"
chmod 600 "${KUBECONFIG}"

unwrap() {
  local file="$1"
  local field="$2"
  jq -cer --arg field "${field}" '.[$field].value // .[$field]' "${file}"
}

merge_cluster_metadata() {
  local metadata_file="$1"
  local cluster_id
  local patch
  cluster_id="$(ruby -ryaml -e 'puts YAML.load_file(ARGV.fetch(0)).dig("metadata", "labels", "platform.example.com/cluster-id")' "${metadata_file}")"
  mapfile -t matching_secrets < <(kubectl --context "${platform_context}" get secrets --namespace argocd \
    --selector="argocd.argoproj.io/secret-type=cluster,platform.example.com/cluster-id=${cluster_id}" \
    --output=jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')
  [[ "${#matching_secrets[@]}" -eq 1 ]] || {
    echo "error: expected exactly one Argo cluster Secret for ${cluster_id}" >&2
    return 65
  }
  patch="$(ruby -rjson -ryaml -e '
    metadata = YAML.load_file(ARGV.fetch(0)).fetch("metadata")
    puts({"metadata" => {"labels" => metadata.fetch("labels"), "annotations" => metadata.fetch("annotations")}}.to_json)
  ' "${metadata_file}")"
  kubectl --context "${platform_context}" patch secret "${matching_secrets[0]}" \
    --namespace argocd --type=merge --patch "${patch}"
  if [[ "$(ruby -ryaml -e 'puts YAML.load_file(ARGV.fetch(0)).dig("metadata", "labels", "platform.example.com/edge-address-ready")' "${metadata_file}")" == "false" ]]; then
    kubectl --context "${platform_context}" annotate secret "${matching_secrets[0]}" \
      --namespace argocd platform.example.com/edge-load-balancer-ip- --overwrite >/dev/null
  fi
}

platform_registration="$(unwrap "${platform_gke_output}" cluster_registration)"
platform_name="$(jq -er '.name' <<<"${platform_registration}")"
platform_project="$(jq -er '.project_id' <<<"${platform_registration}")"
platform_region="$(jq -er '.region' <<<"${platform_registration}")"

# Fail closed on every non-secret Terraform/GitOps contract before changing a
# cluster. These rendered documents supply metadata only; the live interface
# is the Argo CD cluster Secrets created below.
ruby "${repo_root}/gitops/tools/render-platform-cluster-metadata.rb" \
  "${platform_gke_output}" "${foundation_output}" > "${work_dir}/platform-cluster-metadata.yaml"
mapfile -t cell_keys < <(jq -er 'keys[]' "${cell_outputs}")
workload_metadata_files=()
for cell_key in "${cell_keys[@]}"; do
  safe_key="$(printf '%s' "${cell_key}" | tr -cd 'a-zA-Z0-9._-')"
  [[ "${safe_key}" == "${cell_key}" && -n "${safe_key}" ]] || { echo 'error: invalid cell output key' >&2; exit 64; }
  cell_output="${work_dir}/${safe_key}.json"
  jq -e --arg key "${cell_key}" '.[$key]' "${cell_outputs}" > "${cell_output}"
  ruby "${repo_root}/gitops/tools/render-cluster-metadata.rb" \
    "${cell_output}" > "${work_dir}/${safe_key}-cluster-metadata.yaml"
  workload_metadata_files+=("${work_dir}/${safe_key}-cluster-metadata.yaml")
  rendered_cluster_id="$(ruby -ryaml -e 'puts YAML.load_file(ARGV.fetch(0)).dig("metadata", "labels", "platform.example.com/cluster-id")' "${work_dir}/${safe_key}-cluster-metadata.yaml")"
  [[ "${rendered_cluster_id}" == "${cell_key}" ]] || { echo 'error: cell bundle key does not match rendered cluster ID' >&2; exit 65; }
done
ruby "${repo_root}/gitops/tools/assert-live-interface.rb" \
  "${work_dir}/platform-cluster-metadata.yaml" \
  "${workload_metadata_files[@]}"
ruby "${repo_root}/scripts/pipeline/render-kcc-contexts.rb" \
  "${cell_outputs}" "${repo_root}/gitops/platform/edge-applications.yaml" > "${work_dir}/kcc-contexts.yaml"
edge_owner_metadata="$(ruby -ryaml -e '
  files = ARGV.map { |path| [path, YAML.load_file(path)] }
  prod = files.select { |_path, doc| doc.dig("metadata", "labels", "platform.example.com/environment") == "prod" }
  abort "no production workload metadata is available for edge ownership" if prod.empty?
  chosen = prod.min_by do |_path, doc|
    labels = doc.fetch("metadata").fetch("labels")
    [labels.fetch("platform.example.com/ring"), labels.fetch("platform.example.com/cell"), labels.fetch("platform.example.com/cluster-id")]
  end
  puts chosen.fetch(0)
' "${workload_metadata_files[@]}")"
ruby "${repo_root}/gitops/tools/render-edge-metadata.rb" \
  "${edge_owner_metadata}" "${edge_input}" > "${work_dir}/edge-metadata-phase-one.yaml"
ruby "${repo_root}/gitops/tools/assert-live-interface.rb" "${work_dir}/edge-metadata-phase-one.yaml"

gcloud container clusters get-credentials "${platform_name}" \
  --project="${platform_project}" --region="${platform_region}"
platform_context="$(kubectl config current-context)"

helm repo add argo https://argoproj.github.io/argo-helm --force-update
helm upgrade --install argocd argo/argo-cd \
  --version "${argocd_chart_version}" \
  --namespace argocd --create-namespace --atomic --wait \
  --set configs.params.application\.namespaces='*'
kubectl wait --for=condition=Established crd/applications.argoproj.io crd/applicationsets.argoproj.io --timeout=180s

bundle="${work_dir}/config-connector-${config_connector_version}.tar.gz"
gcloud storage cp "gs://configconnector-operator/${config_connector_version}/release-bundle.tar.gz" "${bundle}"
mkdir -p "${work_dir}/config-connector"
tar -xzf "${bundle}" -C "${work_dir}/config-connector"
operator_manifest="$(find "${work_dir}/config-connector" -type f -name configconnector-operator.yaml -print -quit)"
[[ -n "${operator_manifest}" ]] || { echo 'error: pinned Config Connector bundle lacks the operator manifest' >&2; exit 65; }
kubectl --context "${platform_context}" apply -f "${operator_manifest}"
kubectl --context "${platform_context}" wait --for=condition=Established crd/configconnectors.core.cnrm.cloud.google.com --timeout=180s
kubectl --context "${platform_context}" wait --for=condition=Established crd/configconnectorcontexts.core.cnrm.cloud.google.com --timeout=180s
kubectl --context "${platform_context}" wait --for=condition=Available deployment/configconnector-operator \
  --namespace configconnector-operator-system --timeout=300s
cat > "${work_dir}/config-connector.yaml" <<'EOF'
apiVersion: core.cnrm.cloud.google.com/v1beta1
kind: ConfigConnector
metadata:
  name: configconnector.core.cnrm.cloud.google.com
spec:
  mode: namespaced
EOF
kubectl --context "${platform_context}" apply -f "${work_dir}/config-connector.yaml"
kubectl --context "${platform_context}" rollout status statefulset/cnrm-controller-manager \
  --namespace cnrm-system --timeout=300s
kubectl --context "${platform_context}" apply -f "${work_dir}/kcc-contexts.yaml"

mapfile -t platform_metadata_args < <(ruby -ryaml -e '
  doc = YAML.load_file(ARGV.fetch(0))
  doc.dig("metadata", "labels").sort.each { |key, value| puts "--label=#{key}=#{value}" }
  doc.dig("metadata", "annotations").sort.each { |key, value| puts "--annotation=#{key}=#{value}" }
' "${work_dir}/platform-cluster-metadata.yaml")
argocd cluster add "${platform_context}" --name "${platform_name}" \
  --yes --upsert --core --kube-context "${platform_context}" \
  "${platform_metadata_args[@]}"

for cell_key in "${cell_keys[@]}"; do
  safe_key="$(printf '%s' "${cell_key}" | tr -cd 'a-zA-Z0-9._-')"
  [[ "${safe_key}" == "${cell_key}" && -n "${safe_key}" ]] || { echo 'error: invalid cell output key' >&2; exit 64; }
  cell_output="${work_dir}/${safe_key}.json"
  registration="$(unwrap "${cell_output}" cluster_registration)"
  cluster_id="$(jq -er '.cluster_id' <<<"${registration}")"
  cluster_name="$(jq -er '.name' <<<"${registration}")"
  cluster_project="$(jq -er '.project_id' <<<"${registration}")"
  cluster_region="$(jq -er '.region' <<<"${registration}")"
  gcloud container clusters get-credentials "${cluster_name}" \
    --project="${cluster_project}" --region="${cluster_region}"
  workload_context="$(kubectl config current-context)"

  mapfile -t metadata_args < <(ruby -ryaml -e '
    doc = YAML.load_file(ARGV.fetch(0))
    doc.dig("metadata", "labels").sort.each { |key, value| puts "--label=#{key}=#{value}" }
    doc.dig("metadata", "annotations").sort.each { |key, value| puts "--annotation=#{key}=#{value}" }
  ' "${work_dir}/${safe_key}-cluster-metadata.yaml")
  argocd cluster add "${workload_context}" --name "${cluster_id}" \
    --yes --upsert --core --kube-context "${platform_context}" \
    "${metadata_args[@]}"
done

certificate_map_ref="$(jq -er '.certificate_map_ref' "${edge_input}")"
if [[ "${certificate_map_ref}" =~ ^projects/([^/]+)/locations/global/certificateMaps/([^/]+)$ ]]; then
  certificate_project="${BASH_REMATCH[1]}"
  certificate_map_name="${BASH_REMATCH[2]}"
else
  echo 'error: invalid certificate map reference' >&2
  exit 65
fi
gcloud certificate-manager maps describe "${certificate_map_name}" \
  --project="${certificate_project}" --location=global --format='value(name)' >/dev/null
merge_cluster_metadata "${work_dir}/edge-metadata-phase-one.yaml"

ruby -ryaml -e '
  document = YAML.load_file(ARGV.fetch(0))
  document.dig("spec", "source")["repoURL"] = ARGV.fetch(1)
  document.dig("spec", "source")["targetRevision"] = ARGV.fetch(2)
  puts YAML.dump(document)
' "${repo_root}/gitops/bootstrap/root-application.yaml" "${gitops_repository_url}" "${source_revision}" > "${work_dir}/root-application.yaml"
kubectl --context "${platform_context}" apply -f "${work_dir}/root-application.yaml"

kubectl --context "${platform_context}" wait \
  --namespace kcc-edge-prod \
  --for=condition=Ready \
  computeaddress.compute.cnrm.cloud.google.com/prod-products \
  --timeout=900s
load_balancer_ip="$(kubectl --context "${platform_context}" get \
  computeaddress.compute.cnrm.cloud.google.com/prod-products \
  --namespace kcc-edge-prod --output=jsonpath='{.status.address}')"
[[ -n "${load_balancer_ip}" ]] || { echo 'error: Ready ComputeAddress has no status.address' >&2; exit 65; }
jq --arg load_balancer_ip "${load_balancer_ip}" '. + {load_balancer_ip: $load_balancer_ip}' \
  "${edge_input}" > "${work_dir}/edge-input-phase-two.json"
ruby "${repo_root}/gitops/tools/render-edge-metadata.rb" \
  "${edge_owner_metadata}" "${work_dir}/edge-input-phase-two.json" > "${work_dir}/edge-metadata-phase-two.yaml"
ruby "${repo_root}/gitops/tools/assert-live-interface.rb" "${work_dir}/edge-metadata-phase-two.yaml"
merge_cluster_metadata "${work_dir}/edge-metadata-phase-two.yaml"

echo "Platform bootstrap reconciled ${#cell_keys[@]} workload cluster registrations without retaining local credentials."
