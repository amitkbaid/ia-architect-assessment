#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
[[ $# -eq 4 ]] || { echo 'usage: automated-mig-rollout.sh <environment> <db-cluster> <terraform-output.json> <expected-image-self-link>' >&2; exit 64; }
environment="$1"
db_cluster="$2"
output_file="$3"
expected_image="$4"
runtime="$(jq -cer '.runtime_interface.value // .runtime_interface' "${output_file}")"
project="$(jq -er '.project_id' <<<"${runtime}")"
region="$(jq -er '.region' <<<"${runtime}")"
mig="$(jq -er '.name' <<<"${runtime}")"
template="$(jq -er '.instance_template_self_link' <<<"${runtime}")"

template_image="$(gcloud compute instance-templates describe "${template##*/}" --project="${project}" --format='value(properties.disks[0].initializeParams.sourceImage)')"
[[ "${template_image}" == "${expected_image}" ]] || { echo 'error: MIG instance template does not use the Packer image handoff' >&2; exit 65; }

list_instances() {
  gcloud compute instance-groups managed list-instances "${mig}" --project="${project}" --region="${region}" --format=json
}
wait_stable() {
  gcloud compute instance-groups managed wait-until "${mig}" --project="${project}" --region="${region}" --stable --timeout=900
}
node_zone() {
  list_instances | jq -er --arg name "$1" '.[] | select(.instance | endswith("/" + $name)) | .instance | split("/") | .[index("zones") + 1]'
}
recovery_state() {
  local node="$1"
  local zone
  zone="$(node_zone "${node}")"
  gcloud compute ssh "${node}" --project="${project}" --zone="${zone}" --internal-ip --quiet \
    --command="sudo -u postgres psql -Atqc 'select pg_is_in_recovery()'" 2>/dev/null
}
refresh_trust() {
  "${repo_root}/scripts/pipeline/materialize-gce-known-hosts.sh" "${output_file}" "${RUNNER_TEMP}/known_hosts"
  export ANSIBLE_SSH_ARGS="-o UserKnownHostsFile=${RUNNER_TEMP}/known_hosts -o StrictHostKeyChecking=yes"
}
run_operation() {
  local operation="$1" node="$2" verb="$3"
  AUTOMATED_MAINTENANCE=1 "${repo_root}/scripts/pipeline/shared-ansible-runner.sh" \
    "${operation}" "${environment}" "${db_cluster}" "${output_file}" "${node}" "${verb}:${db_cluster}:${node}"
}

mapfile -t nodes < <(list_instances | jq -er '.[].instance | split("/")[-1]' | sort)
[[ "${#nodes[@]}" -eq 2 ]] || { echo 'error: expected exactly two managed PostgreSQL instances' >&2; exit 65; }
wait_stable
refresh_trust

primary=''
replica=''
for node in "${nodes[@]}"; do
  state="$(recovery_state "${node}" || true)"
  [[ "${state}" == "f" ]] && primary="${node}"
  [[ "${state}" == "t" ]] && replica="${node}"
done

if [[ -z "${primary}" || -z "${replica}" ]]; then
  primary="${nodes[0]}"
  run_operation post-mig-change "${primary}" UPDATE-ENDPOINT
elif list_instances | jq -e --arg template "${template}" 'length == 2 and all(.[]; .currentAction == "NONE" and .version.instanceTemplate == $template)' >/dev/null; then
  # A database/runtime-only change does not rotate healthy instances that are
  # already on the intended template. Reconcile configuration and topology.
  run_operation post-mig-change "${primary}" UPDATE-ENDPOINT
else
  gcloud compute instance-groups managed recreate-instances "${mig}" --project="${project}" --region="${region}" --instances="${replica}" --quiet
  wait_stable
  refresh_trust
  run_operation post-mig-change "${primary}" UPDATE-ENDPOINT
  run_operation failover "${replica}" PROMOTE
  gcloud compute instance-groups managed recreate-instances "${mig}" --project="${project}" --region="${region}" --instances="${primary}" --quiet
  wait_stable
  refresh_trust
  run_operation reseed "${primary}" RESEED
fi

list_instances | jq -e --arg template "${template}" 'length == 2 and all(.[]; .currentAction == "NONE" and .version.instanceTemplate == $template)' >/dev/null
echo "MIG ${mig} reached the intended template and PostgreSQL topology."
