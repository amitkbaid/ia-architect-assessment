#!/usr/bin/env bash
set -euo pipefail

repo_root="${REPO_ROOT_OVERRIDE:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)}"

[[ $# -eq 2 ]] || {
  echo 'usage: changed-terraform-roots.sh <base-revision> <head-revision>' >&2
  exit 64
}

base_revision="$1"
head_revision="$2"

if [[ "${base_revision}" =~ ^0{40}$ ]]; then
  base_revision="$(git -C "${repo_root}" hash-object -t tree /dev/null)"
else
  git -C "${repo_root}" cat-file -e "${base_revision}^{commit}"
fi
git -C "${repo_root}" cat-file -e "${head_revision}^{commit}"

changed_files=()
while IFS= read -r changed_file; do
  changed_files+=("${changed_file}")
done < <(git -C "${repo_root}" diff --name-only "${base_revision}" "${head_revision}")

declare -a ordered_roots=(
  terraform/roots/organization
  terraform/roots/networking/shared-vpc
  terraform/roots/platform/foundation
  terraform/roots/platform/gke
  terraform/roots/environments/dev/foundation
  terraform/roots/environments/stage/foundation
  terraform/roots/environments/uat/foundation
  terraform/roots/environments/prod/foundation
  terraform/roots/environments/dev/database
  terraform/roots/environments/stage/database
  terraform/roots/environments/uat/database
  terraform/roots/environments/prod/database
  terraform/roots/environments/dev/cells/cell-01
  terraform/roots/environments/stage/cells/cell-01
  terraform/roots/environments/uat/cells/cell-01
  terraform/roots/environments/uat/cells/cell-02
  terraform/roots/environments/prod/cells/cell-01
  terraform/roots/environments/prod/cells/cell-02
  terraform/roots/environments/prod/cells/cell-03
  terraform/roots/environments/prod/cells/cell-04
  terraform/roots/environments/prod/cells/cell-05
  terraform/roots/environments/prod/cells/cell-06
  terraform/roots/environments/prod/cells/cell-07
  terraform/roots/environments/prod/cells/cell-08
)

rollout_phase="${ROLLOUT_PHASE:-full}"
case "${rollout_phase}" in
  organization)
    printf '%s\n' terraform/roots/organization
    exit 0
    ;;
  networking)
    printf '%s\n' terraform/roots/networking/shared-vpc
    exit 0
    ;;
  platform-foundation)
    printf '%s\n' terraform/roots/platform/foundation
    exit 0
    ;;
  infrastructure)
    printf '%s\n' "${ordered_roots[@]:3}"
    exit 0
    ;;
  bootstrap|gitops)
    exit 0
    ;;
  full) ;;
  *) echo "error: invalid ROLLOUT_PHASE ${rollout_phase}" >&2; exit 64 ;;
esac

selected=()
select_from=999

if [[ "${FORCE_DATABASE_ROOTS:-0}" == "1" ]]; then
  for index in "${!ordered_roots[@]}"; do
    [[ "${ordered_roots[${index}]}" == */database ]] && selected[${index}]=1
  done
fi

for changed_file in ${changed_files[@]+"${changed_files[@]}"}; do
  if [[ "${changed_file}" == examples/terraform/*/terraform.tfvars.example ]]; then
    changed_file="terraform/roots/${changed_file#examples/terraform/}"
    changed_file="${changed_file%/terraform.tfvars.example}/terraform.tfvars"
  fi
  case "${changed_file}" in
    terraform/modules/*|policy/*)
      select_from=0
      ;;
  esac

  for index in "${!ordered_roots[@]}"; do
    root="${ordered_roots[${index}]}"
    if [[ "${changed_file}" == "${root}/"* ]]; then
      selected[${index}]=1
      case "${root}" in
        terraform/roots/organization) (( index < select_from )) && select_from=${index} ;;
        terraform/roots/networking/shared-vpc) (( index < select_from )) && select_from=${index} ;;
        terraform/roots/platform/foundation) (( index < select_from )) && select_from=${index} ;;
        */foundation)
          environment="${root#terraform/roots/environments/}"
          environment="${environment%/foundation}"
          for candidate_index in "${!ordered_roots[@]}"; do
            candidate="${ordered_roots[${candidate_index}]}"
            [[ "${candidate}" == "terraform/roots/environments/${environment}/"* ]] && selected[${candidate_index}]=1
          done
          ;;
      esac
    fi
  done
done

if (( select_from < 999 )); then
  for index in "${!ordered_roots[@]}"; do
    (( index >= select_from )) && selected[${index}]=1
  done
fi

for index in "${!ordered_roots[@]}"; do
  [[ -n "${selected[${index}]:-}" ]] && printf '%s\n' "${ordered_roots[${index}]}"
done

exit 0
