#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
fixture="$(mktemp -d "${TMPDIR:-/tmp}/ia-root-selection.XXXXXX")"
trap 'rm -rf "${fixture}"' EXIT

git -C "${fixture}" init -q
git -C "${fixture}" config user.name validation
git -C "${fixture}" config user.email validation@example.invalid
printf 'baseline\n' >"${fixture}/README.md"
mkdir -p "${fixture}/automation"
printf 'full\n' >"${fixture}/automation/rollout-phase"
git -C "${fixture}" add README.md automation/rollout-phase
git -C "${fixture}" commit -qm baseline
base="$(git -C "${fixture}" rev-parse HEAD)"

mkdir -p "${fixture}/terraform/roots/environments/dev/foundation"
printf '# fixture\n' >"${fixture}/terraform/roots/environments/dev/foundation/main.tf"
git -C "${fixture}" add terraform
git -C "${fixture}" commit -qm dev-foundation
head="$(git -C "${fixture}" rev-parse HEAD)"

actual="$(REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/changed-terraform-roots.sh" "${base}" "${head}")"
expected=$'terraform/roots/environments/dev/foundation\nterraform/roots/environments/dev/database\nterraform/roots/environments/dev/cells/cell-01'
[[ "${actual}" == "${expected}" ]] || { echo 'error: environment dependency expansion failed' >&2; exit 1; }

base="${head}"
mkdir -p "${fixture}/terraform/modules/project"
printf '# fixture\n' >"${fixture}/terraform/modules/project/main.tf"
git -C "${fixture}" add terraform
git -C "${fixture}" commit -qm shared-module
head="$(git -C "${fixture}" rev-parse HEAD)"
actual="$(REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/changed-terraform-roots.sh" "${base}" "${head}")"
[[ "$(printf '%s\n' "${actual}" | wc -l | tr -d ' ')" == 24 ]] || { echo 'error: shared-module change did not select all 24 deployable roots' >&2; exit 1; }
[[ "$(printf '%s\n' "${actual}" | head -1)" == 'terraform/roots/organization' ]] || exit 1
[[ "$(printf '%s\n' "${actual}" | tail -1)" == 'terraform/roots/environments/prod/cells/cell-08' ]] || exit 1

actual="$(REPO_ROOT_OVERRIDE="${fixture}" FORCE_DATABASE_ROOTS=1 "${repo_root}/scripts/pipeline/changed-terraform-roots.sh" "${head}" "${head}")"
expected=$'terraform/roots/environments/dev/database\nterraform/roots/environments/stage/database\nterraform/roots/environments/uat/database\nterraform/roots/environments/prod/database'
[[ "${actual}" == "${expected}" ]] || { echo 'error: immutable-image handoff did not select every database root' >&2; exit 1; }

base="${head}"
mkdir -p "${fixture}/gitops/environments/prod/rings/ring-01/cells/cell-01"
printf '# fixture\n' >"${fixture}/gitops/environments/prod/rings/ring-01/cells/cell-01/kustomization.yaml"
git -C "${fixture}" add gitops
git -C "${fixture}" commit -qm gitops
head="$(git -C "${fixture}" rev-parse HEAD)"
classification="$(REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/classify-rollout.sh" "${base}" "${head}")"
grep -Fxq 'gitops=true' <<<"${classification}" || { echo 'error: GitOps change was not classified' >&2; exit 1; }
grep -Fxq 'terraform=false' <<<"${classification}" || { echo 'error: GitOps-only change incorrectly selected Terraform' >&2; exit 1; }

base="${head}"
mkdir -p "${fixture}/examples/terraform/environments/uat/database"
printf '# fixture\n' >"${fixture}/examples/terraform/environments/uat/database/terraform.tfvars.example"
git -C "${fixture}" add examples
git -C "${fixture}" commit -qm reviewed-tfvars
head="$(git -C "${fixture}" rev-parse HEAD)"
actual="$(REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/changed-terraform-roots.sh" "${base}" "${head}")"
[[ "${actual}" == 'terraform/roots/environments/uat/database' ]] || { echo 'error: reviewed tfvars did not select its exact root' >&2; exit 1; }

base="${head}"
mkdir -p "${fixture}/automation/requests/onboarding"
printf 'example\n' >"${fixture}/automation/requests/onboarding/customer201.example.yaml"
git -C "${fixture}" add automation
git -C "${fixture}" commit -qm request-example
head="$(git -C "${fixture}" rev-parse HEAD)"
classification="$(REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/classify-rollout.sh" "${base}" "${head}")"
grep -Fxq 'onboarding=false' <<<"${classification}" || { echo 'error: an example request would execute after merge' >&2; exit 1; }

base="${head}"
printf 'request\n' >"${fixture}/automation/requests/onboarding/customer203.yaml"
git -C "${fixture}" add automation
git -C "${fixture}" commit -qm live-request
head="$(git -C "${fixture}" rev-parse HEAD)"
classification="$(REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/classify-rollout.sh" "${base}" "${head}")"
grep -Fxq 'onboarding=true' <<<"${classification}" || { echo 'error: a live onboarding request was not classified' >&2; exit 1; }

base="${head}"
mkdir -p "${fixture}/ansible/roles/postgresql_runtime/tasks"
printf '%s\n' '---' >"${fixture}/ansible/roles/postgresql_runtime/tasks/main.yml"
git -C "${fixture}" add ansible
git -C "${fixture}" commit -qm runtime-ansible
head="$(git -C "${fixture}" rev-parse HEAD)"
classification="$(REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/classify-rollout.sh" "${base}" "${head}")"
grep -Fxq 'database=true' <<<"${classification}" || { echo 'error: runtime Ansible change was not classified for database reconciliation' >&2; exit 1; }
grep -Fxq 'image=false' <<<"${classification}" || { echo 'error: runtime-only Ansible change incorrectly selected an image build' >&2; exit 1; }

base="${head}"
printf 'bootstrap\n' >"${fixture}/automation/rollout-phase"
git -C "${fixture}" add automation/rollout-phase
git -C "${fixture}" commit -qm staged-bootstrap
head="$(git -C "${fixture}" rev-parse HEAD)"
classification="$(REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/classify-rollout.sh" "${base}" "${head}")"
grep -Fxq 'phase=bootstrap' <<<"${classification}" || { echo 'error: bootstrap phase was not classified' >&2; exit 1; }
grep -Fxq 'bootstrap=true' <<<"${classification}" || { echo 'error: bootstrap phase did not select bootstrap' >&2; exit 1; }
bootstrap_commit="${head}"
mkdir -p "${fixture}/gitops/unsafe"
printf 'unsafe\n' >"${fixture}/gitops/unsafe/kustomization.yaml"
git -C "${fixture}" add gitops
git -C "${fixture}" commit -qm invalid-bootstrap-scope
invalid_head="$(git -C "${fixture}" rev-parse HEAD)"
if REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/classify-rollout.sh" "${bootstrap_commit}" "${invalid_head}" >/dev/null 2>&1; then
  echo 'error: bootstrap phase accepted an out-of-scope GitOps change' >&2
  exit 1
fi
git -C "${fixture}" switch -qc valid-phase-chain "${bootstrap_commit}"
head="${bootstrap_commit}"

base="${head}"
printf 'organization\n' >"${fixture}/automation/rollout-phase"
git -C "${fixture}" add automation/rollout-phase
git -C "${fixture}" commit -qm staged-organization
head="$(git -C "${fixture}" rev-parse HEAD)"
classification="$(REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/classify-rollout.sh" "${base}" "${head}")"
grep -Fxq 'phase=organization' <<<"${classification}" || { echo 'error: organization phase was not classified' >&2; exit 1; }
actual="$(REPO_ROOT_OVERRIDE="${fixture}" ROLLOUT_PHASE=organization "${repo_root}/scripts/pipeline/changed-terraform-roots.sh" "${base}" "${head}")"
[[ "${actual}" == 'terraform/roots/organization' ]] || { echo 'error: organization phase selected the wrong root' >&2; exit 1; }

base="${head}"
printf 'networking\n' >"${fixture}/automation/rollout-phase"
git -C "${fixture}" add automation/rollout-phase
git -C "${fixture}" commit -qm staged-networking
head="$(git -C "${fixture}" rev-parse HEAD)"
REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/classify-rollout.sh" "${base}" "${head}" >/dev/null
actual="$(REPO_ROOT_OVERRIDE="${fixture}" ROLLOUT_PHASE=networking "${repo_root}/scripts/pipeline/changed-terraform-roots.sh" "${base}" "${head}")"
[[ "${actual}" == 'terraform/roots/networking/shared-vpc' ]] || { echo 'error: networking phase selected the wrong root' >&2; exit 1; }

base="${head}"
printf 'platform-foundation\n' >"${fixture}/automation/rollout-phase"
git -C "${fixture}" add automation/rollout-phase
git -C "${fixture}" commit -qm staged-platform-foundation
head="$(git -C "${fixture}" rev-parse HEAD)"
REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/classify-rollout.sh" "${base}" "${head}" >/dev/null
actual="$(REPO_ROOT_OVERRIDE="${fixture}" ROLLOUT_PHASE=platform-foundation "${repo_root}/scripts/pipeline/changed-terraform-roots.sh" "${base}" "${head}")"
[[ "${actual}" == 'terraform/roots/platform/foundation' ]] || { echo 'error: platform-foundation phase selected the wrong root' >&2; exit 1; }

base="${head}"
printf 'infrastructure\n' >"${fixture}/automation/rollout-phase"
git -C "${fixture}" add automation/rollout-phase
git -C "${fixture}" commit -qm staged-infrastructure
head="$(git -C "${fixture}" rev-parse HEAD)"
REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/classify-rollout.sh" "${base}" "${head}" >/dev/null
actual="$(REPO_ROOT_OVERRIDE="${fixture}" ROLLOUT_PHASE=infrastructure "${repo_root}/scripts/pipeline/changed-terraform-roots.sh" "${base}" "${head}")"
[[ "$(printf '%s\n' "${actual}" | wc -l | tr -d ' ')" == '21' ]] || { echo 'error: infrastructure phase did not select exactly 21 post-foundation roots' >&2; exit 1; }
[[ "$(printf '%s\n' "${actual}" | head -1)" == 'terraform/roots/platform/gke' && "$(printf '%s\n' "${actual}" | tail -1)" == 'terraform/roots/environments/prod/cells/cell-08' ]] || { echo 'error: infrastructure phase root boundaries are wrong' >&2; exit 1; }

base="${head}"
printf 'gitops\n' >"${fixture}/automation/rollout-phase"
git -C "${fixture}" add automation/rollout-phase
git -C "${fixture}" commit -qm staged-gitops
head="$(git -C "${fixture}" rev-parse HEAD)"
REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/classify-rollout.sh" "${base}" "${head}" >/dev/null
[[ -z "$(REPO_ROOT_OVERRIDE="${fixture}" ROLLOUT_PHASE=gitops "${repo_root}/scripts/pipeline/changed-terraform-roots.sh" "${base}" "${head}")" ]] || { echo 'error: gitops phase selected Terraform roots' >&2; exit 1; }

base="${head}"
printf 'full\n' >"${fixture}/automation/rollout-phase"
git -C "${fixture}" add automation/rollout-phase
git -C "${fixture}" commit -qm staged-complete
head="$(git -C "${fixture}" rev-parse HEAD)"
classification="$(REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/classify-rollout.sh" "${base}" "${head}")"
grep -Fxq 'phase=full' <<<"${classification}" || { echo 'error: final full phase was not classified' >&2; exit 1; }
grep -Fxq 'gitops=true' <<<"${classification}" || { echo 'error: final full transition did not advance GitOps' >&2; exit 1; }

base="${head}"
printf 'networking\n' >"${fixture}/automation/rollout-phase"
git -C "${fixture}" add automation/rollout-phase
git -C "${fixture}" commit -qm invalid-phase-jump
head="$(git -C "${fixture}" rev-parse HEAD)"
if REPO_ROOT_OVERRIDE="${fixture}" "${repo_root}/scripts/pipeline/classify-rollout.sh" "${base}" "${head}" >/dev/null 2>&1; then
  echo 'error: full phase accepted a jump directly to networking' >&2
  exit 1
fi

echo 'Terraform changed-root ordering and dependency expansion passed.'
