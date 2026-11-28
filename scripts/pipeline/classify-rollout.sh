#!/usr/bin/env bash
set -euo pipefail

[[ $# -eq 2 ]] || { echo 'usage: classify-rollout.sh <base-revision> <head-revision>' >&2; exit 64; }
repo_root="${REPO_ROOT_OVERRIDE:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)}"
base="$1"
head="$2"
if [[ "${base}" =~ ^0{40}$ ]]; then
  base="$(git -C "${repo_root}" hash-object -t tree /dev/null)"
else
  git -C "${repo_root}" cat-file -e "${base}^{commit}"
fi
git -C "${repo_root}" cat-file -e "${head}^{commit}"

terraform=false
bootstrap=false
foundation=false
image=false
gitops=false
database=false
onboarding=false
data_refresh=false
rollout_phase="$(git -C "${repo_root}" show "${head}:automation/rollout-phase" 2>/dev/null | tr -d '[:space:]')"
[[ -n "${rollout_phase}" ]] || { echo 'error: automation/rollout-phase is required' >&2; exit 66; }
[[ "${rollout_phase}" =~ ^(full|bootstrap|organization|networking|platform-foundation|infrastructure|gitops)$ ]] || { echo 'error: invalid automation/rollout-phase' >&2; exit 64; }
base_phase="$(git -C "${repo_root}" show "${base}:automation/rollout-phase" 2>/dev/null | tr -d '[:space:]' || true)"
[[ -n "${base_phase}" ]] || base_phase=full
[[ "${base_phase}" =~ ^(full|bootstrap|organization|networking|platform-foundation|infrastructure|gitops)$ ]] || { echo 'error: invalid base automation/rollout-phase' >&2; exit 64; }

if [[ "${rollout_phase}" != "${base_phase}" ]]; then
  expected_phase=''
  case "${base_phase}" in
    full) expected_phase=bootstrap ;;
    bootstrap) expected_phase=organization ;;
    organization) expected_phase=networking ;;
    networking) expected_phase=platform-foundation ;;
    platform-foundation) expected_phase=infrastructure ;;
    infrastructure) expected_phase=gitops ;;
    gitops) expected_phase=full ;;
  esac
  [[ "${rollout_phase}" == "${expected_phase}" ]] || {
    echo "error: invalid rollout phase transition ${base_phase} -> ${rollout_phase}; expected ${expected_phase}" >&2
    exit 65
  }
fi

while IFS= read -r path; do
  case "${path}" in
    terraform/roots/bootstrap/*|examples/terraform/bootstrap/*) bootstrap=true ;;
    terraform/*|examples/terraform/*|policy/*) terraform=true ;;
  esac
  case "${path}" in
    terraform/roots/organization/*|terraform/roots/networking/shared-vpc/*|terraform/roots/platform/foundation/*|examples/terraform/organization/*|examples/terraform/networking/shared-vpc/*|examples/terraform/platform/foundation/*|terraform/modules/*|policy/*) foundation=true ;;
  esac
  case "${path}" in
    packer/*|ansible/playbooks/image-build.yml|ansible/roles/image_*/*|ansible/roles/base_hardening/*|ansible/roles/postgresql_packages/*|ansible/requirements.*) image=true ;;
  esac
  case "${path}" in
    gitops/*|helm/*) gitops=true ;;
  esac
  case "${path}" in
    terraform/roots/environments/*/database/*|terraform/modules/postgresql-stateful-mig/*) database=true ;;
    ansible/ansible.cfg|ansible/requirements.*|ansible/inventories/*|ansible/inventories/**/*|ansible/playbooks/*|ansible/roles/*|ansible/roles/**/*) database=true ;;
  esac
  case "${path}" in
    automation/requests/onboarding/*.example.yaml|automation/requests/data-refresh/*.example.yaml) ;;
    automation/requests/onboarding/*.yaml) onboarding=true ;;
    automation/requests/data-refresh/*.yaml) data_refresh=true ;;
  esac
done < <(git -C "${repo_root}" diff --name-only "${base}" "${head}")

if [[ "${rollout_phase}" != 'full' ]]; then
  while IFS= read -r staged_path; do
    case "${staged_path}" in
      automation/rollout-phase|docs/*|README.md|AGENTS.md|.gitignore) continue ;;
    esac
    allowed=false
    case "${rollout_phase}:${staged_path}" in
      bootstrap:terraform/roots/bootstrap/*|bootstrap:examples/terraform/bootstrap/*|bootstrap:policy/*) allowed=true ;;
      organization:terraform/roots/organization/*|organization:examples/terraform/organization/*|organization:policy/*) allowed=true ;;
      networking:terraform/roots/networking/shared-vpc/*|networking:examples/terraform/networking/shared-vpc/*|networking:policy/*) allowed=true ;;
      platform-foundation:terraform/roots/platform/foundation/*|platform-foundation:examples/terraform/platform/foundation/*|platform-foundation:policy/*) allowed=true ;;
      infrastructure:terraform/roots/platform/gke/*|infrastructure:terraform/roots/environments/*|infrastructure:examples/terraform/platform/gke/*|infrastructure:examples/terraform/environments/*|infrastructure:packer/*|infrastructure:ansible/*|infrastructure:policy/*) allowed=true ;;
      gitops:gitops/*|gitops:helm/*) allowed=true ;;
    esac
    [[ "${allowed}" == 'true' ]] || { echo "error: ${staged_path} is outside rollout phase ${rollout_phase}" >&2; exit 65; }
  done < <(git -C "${repo_root}" diff --name-only "${base}" "${head}")

  bootstrap=false foundation=false terraform=false image=false gitops=false database=false onboarding=false data_refresh=false
  case "${rollout_phase}" in
    bootstrap) bootstrap=true ;;
    organization|networking|platform-foundation) terraform=true; foundation=true ;;
    infrastructure) terraform=true; image=true; database=true ;;
    gitops) gitops=true ;;
  esac
elif git -C "${repo_root}" diff --name-only "${base}" "${head}" -- automation/rollout-phase | grep -q .; then
  # Returning to normal operation advances and verifies the root GitOps SHA.
  gitops=true
fi

printf 'phase=%s\nterraform=%s\nbootstrap=%s\nfoundation=%s\nimage=%s\ngitops=%s\ndatabase=%s\nonboarding=%s\ndata_refresh=%s\n' \
  "${rollout_phase}" "${terraform}" "${bootstrap}" "${foundation}" "${image}" "${gitops}" "${database}" "${onboarding}" "${data_refresh}"
