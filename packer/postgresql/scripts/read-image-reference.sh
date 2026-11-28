#!/usr/bin/env bash
set -euo pipefail

manifest_path="${1:-packer-manifest.json}"

if [[ ! -f "${manifest_path}" ]]; then
  printf 'manifest not found: %s\n' "${manifest_path}" >&2
  exit 2
fi

image_self_link="$(
  jq -er '
    .last_run_uuid as $run
    | [.builds[] | select(.packer_run_uuid == $run and .name == "postgresql.googlecompute.postgresql")]
    | if length != 1 then error("expected exactly one PostgreSQL build in last run") else .[0] end
    | .custom_data
    | select(.schema_version == "1")
    | .image_self_link
    | select(test("^projects/[a-z][a-z0-9-]{4,28}[a-z0-9]/global/images/[a-z]([-a-z0-9]{0,61}[a-z0-9])?$"))
  ' "${manifest_path}"
)"

printf '%s\n' "${image_self_link}"

