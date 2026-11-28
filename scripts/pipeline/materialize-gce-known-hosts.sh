#!/usr/bin/env bash
set -euo pipefail

[[ $# -eq 2 ]] || { echo 'usage: materialize-gce-known-hosts.sh <terraform-output.json> <output-file>' >&2; exit 64; }
interface_file="$1"
output_file="$2"
project="$(jq -er '.runtime_interface.value.project_id // .runtime_interface.project_id' "${interface_file}")"
region="$(jq -er '.runtime_interface.value.region // .runtime_interface.region' "${interface_file}")"
mig="$(jq -er '.runtime_interface.value.name // .runtime_interface.name' "${interface_file}")"

umask 077
: >"${output_file}"
gcloud compute instance-groups managed list-instances "${mig}" --project="${project}" --region="${region}" --format=json |
  jq -er '.[].instance' | while IFS= read -r instance_url; do
    name="${instance_url##*/}"
    zone="$(awk -F/ '{for(i=1;i<=NF;i++) if($i=="zones") print $(i+1)}' <<<"${instance_url}")"
    ip="$(gcloud compute instances describe "${name}" --project="${project}" --zone="${zone}" --format='value(networkInterfaces[0].networkIP)')"
    attributes="$(gcloud compute instances get-guest-attributes "${name}" --project="${project}" --zone="${zone}" --query-path=hostkeys --format=json)"
    keys="$(jq -r '.. | strings | select(startswith("ssh-ed25519 ") or startswith("ecdsa-sha2-") or startswith("ssh-rsa "))' <<<"${attributes}" | sort -u)"
    [[ -n "${ip}" && -n "${keys}" ]] || { echo "error: verified guest-attribute host keys unavailable for ${name}" >&2; exit 65; }
    while IFS= read -r key; do
      printf '%s %s\n%s %s\n' "${ip}" "${key}" "${name}" "${key}" >>"${output_file}"
    done <<<"${keys}"
  done

[[ -s "${output_file}" ]] || { echo 'error: no trusted GCE host keys were materialized' >&2; exit 65; }
chmod 600 "${output_file}"
