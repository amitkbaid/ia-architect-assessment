#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
fixture="${repo_root}/scripts/pipeline/tests/database-output.json"
wrapper="${repo_root}/scripts/pipeline/shared-ansible-runner.sh"
instance="prod-main-db-x7f3"

export PIPELINE_VALIDATE_ONLY=1
export GCP_PROJECT_ID=example-prod
export POSTGRES_REPLICATION_PASSWORD=synthetic-validation-only
export AUTOMATED_MAINTENANCE=1

"${wrapper}" post-mig-change prod prod-main "${fixture}" "${instance}" "UPDATE-ENDPOINT:prod-main:${instance}"
"${wrapper}" failover prod prod-main "${fixture}" "${instance}" "PROMOTE:prod-main:${instance}"
"${wrapper}" endpoint-update prod prod-main "${fixture}" "${instance}" "UPDATE-ENDPOINT:prod-main:${instance}"
"${wrapper}" reseed prod prod-main "${fixture}" "${instance}" "RESEED:prod-main:${instance}"
CUSTOMER_ID=customer201 \
CUSTOMER_DATABASE=customer201 \
CUSTOMER_OWNER=customer201_owner \
CUSTOMER_SCHEMAS_CSV=product_a \
CUSTOMER_DATABASE_PASSWORD=synthetic-validation-only \
  "${wrapper}" customer-onboard prod prod-main "${fixture}" '' 'ONBOARD:prod-main:customer201'

if "${wrapper}" failover prod prod-main "${fixture}" "${instance}" 'PROMOTE:wrong-cluster:wrong-instance' >/dev/null 2>&1; then
  echo 'error: mismatched failover confirmation was accepted' >&2
  exit 1
fi

if AUTOMATED_MAINTENANCE=0 "${wrapper}" failover uat prod-main "${fixture}" "${instance}" "PROMOTE:prod-main:${instance}" >/dev/null 2>&1; then
  echo 'error: failover outside the protected automated maintenance path was accepted' >&2
  exit 1
fi

if CUSTOMER_ID='customer;bad' CUSTOMER_DATABASE=customer201 CUSTOMER_OWNER=customer201_owner \
  CUSTOMER_SCHEMAS_CSV=product_a CUSTOMER_DATABASE_PASSWORD=synthetic-validation-only \
  "${wrapper}" customer-onboard prod prod-main "${fixture}" '' 'ONBOARD:prod-main:customer;bad' >/dev/null 2>&1; then
  echo 'error: unsafe customer identifier was accepted' >&2
  exit 1
fi

if CUSTOMER_ID=customer201 CUSTOMER_DATABASE=customer201 CUSTOMER_OWNER=customer201_owner \
  CUSTOMER_SCHEMAS_CSV=product_a CUSTOMER_DATABASE_PASSWORD= \
  "${wrapper}" customer-onboard prod prod-main "${fixture}" '' 'ONBOARD:prod-main:customer201' >/dev/null 2>&1; then
  echo 'error: customer onboarding without a protected password was accepted' >&2
  exit 1
fi

if CUSTOMER_ID=customer201 CUSTOMER_DATABASE=customer201 CUSTOMER_OWNER=customer201_owner \
  CUSTOMER_SCHEMAS_CSV=product_a CUSTOMER_DATABASE_PASSWORD=synthetic-validation-only \
  "${wrapper}" customer-onboard prod prod-main "${fixture}" '' 'ONBOARD:wrong:customer201' >/dev/null 2>&1; then
  echo 'error: mismatched customer-onboarding confirmation was accepted' >&2
  exit 1
fi

ruby "${repo_root}/scripts/ci/validate-kcc-contexts.rb"
ruby "${repo_root}/scripts/ci/validate-edge-bootstrap.rb"
ruby "${repo_root}/scripts/pipeline/validate-edge-input.rb" phase-one \
  "${repo_root}/gitops/interface-values/edge-input.example.json"
ruby "${repo_root}/scripts/ci/validate-actions-pins.rb"
ruby "${repo_root}/scripts/ci/validate-wif-boundaries.rb"
bash "${repo_root}/scripts/ci/validate-terraform-root-selection.sh"

workflow="${repo_root}/.github/workflows/platform-rollout.yml"
[[ -f "${workflow}" ]] || { echo 'error: automatic post-merge workflow is missing' >&2; exit 1; }
if grep -Rqs 'workflow_dispatch:' "${repo_root}/.github/workflows"; then
  echo 'error: manual workflow dispatch remains in the normal rollout workflows' >&2
  exit 1
fi
grep -Fq 'branches: [main]' "${workflow}" || { echo 'error: merged-main trigger is missing' >&2; exit 1; }
grep -Fq 'group: platform-rollout-main' "${workflow}" || { echo 'error: state-changing runs are not serialized' >&2; exit 1; }
for job in classify bootstrap foundation packer terraform platform-gitops database-runtime data-refresh verify rollout-gate; do
  grep -Eq "^  ${job}:" "${workflow}" || { echo "error: ${job} rollout job is missing" >&2; exit 1; }
done
for handoff in GCP_PROTECTED_PLAN_URI GCP_TERRAFORM_INTERFACES_URI image_self_link MASKING_POSTGRES_IMAGE GH_PLATFORM_ADMIN_TOKEN; do
  grep -Fq "${handoff}" "${workflow}" || { echo "error: ${handoff} protected handoff is missing" >&2; exit 1; }
done
grep -Fq 'Plan, enforce OPA, and apply affected roots in dependency order' "${workflow}" || exit 1
grep -Fq "(needs.classify.outputs.phase == 'full' || needs.classify.outputs.phase == 'infrastructure')" "${workflow}" || { echo 'error: steady Terraform job can run before platform-foundation publishes its identity' >&2; exit 1; }
grep -Fq 'Fail unless every applicable rollout stage succeeded' "${workflow}" || exit 1
grep -Fq 'needs: [classify, bootstrap, foundation, terraform, database-runtime]' "${workflow}" || { echo 'error: GitOps does not wait for database/runtime prerequisites' >&2; exit 1; }
grep -Fq "needs.classify.outputs.database == 'true' || needs.classify.outputs.onboarding == 'true' || needs.classify.outputs.data_refresh == 'true'" "${workflow}" || { echo 'error: operation/runtime-only merges do not advance the verified GitOps revision' >&2; exit 1; }
grep -Fq 'environment: ${{ matrix.gh_environment }}' "${workflow}" || { echo 'error: database runtime is not environment-separated' >&2; exit 1; }
grep -Fq 'runner: nonproduction' "${workflow}" || { echo 'error: nonproduction Ansible runner routing is missing' >&2; exit 1; }
grep -Fq 'runner: production' "${workflow}" || { echo 'error: production Ansible runner routing is missing' >&2; exit 1; }
grep -Fq 'git diff --diff-filter=AM' "${workflow}" || { echo 'error: operation request execution does not exclude deleted requests' >&2; exit 1; }
grep -Fq 'GCP_PLATFORM_BOOTSTRAPPED' "${repo_root}/.github/workflows/authenticated-plan.yml" || { echo 'error: first-bootstrap authenticated PR-plan guard is missing' >&2; exit 1; }
grep -Fq 'authenticated-bootstrap-plan.sh' "${repo_root}/.github/workflows/authenticated-plan.yml" || { echo 'error: first bootstrap does not produce a credentialed OPA-evaluated PR plan' >&2; exit 1; }
grep -Fq 'environment: terraform-bootstrap-plan' "${repo_root}/.github/workflows/authenticated-plan.yml" || { echo 'error: first-bootstrap PR plan does not use its isolated environment' >&2; exit 1; }
grep -Fq 'GCP_BOOTSTRAP_PLAN_SERVICE_ACCOUNT' "${repo_root}/.github/workflows/authenticated-plan.yml" || { echo 'error: first-bootstrap PR plan is not separated from the mutation bootstrap identity' >&2; exit 1; }
grep -Fq 'policy/bin/evaluate.sh' "${repo_root}/scripts/pipeline/authenticated-bootstrap-plan.sh" || { echo 'error: first-bootstrap plan does not invoke OPA' >&2; exit 1; }
for phase in full bootstrap organization networking platform-foundation infrastructure gitops; do
  grep -Eq "(^|[|(])${phase}([|)]|$)" "${repo_root}/scripts/pipeline/classify-rollout.sh" || { echo "error: rollout phase ${phase} is unsupported" >&2; exit 1; }
done
grep -Fq 'argocd app sync "${application}" --core --kube-context "${platform_context}"' "${repo_root}/scripts/pipeline/execute-data-refresh.sh" || { echo 'error: data refresh does not use the central Argo control context' >&2; exit 1; }
grep -Fq 'request_digest' "${repo_root}/scripts/pipeline/execute-data-refresh.sh" || { echo 'error: data-refresh completion marker is not content-bound' >&2; exit 1; }
grep -Fq 'ROLLOUT_SMOKE_PATH' "${repo_root}/scripts/pipeline/verify-gitops-rollout.sh" || { echo 'error: external request-path smoke verification is missing' >&2; exit 1; }

application_fixture="$(mktemp -d "${TMPDIR:-/tmp}/ia-applications.XXXXXX")"
trap 'rm -rf "${application_fixture}"' EXIT
product_root="${application_fixture}/gitops/environments/uat/rings/ring-01/cells/cell-01/clusters/uat-r01-c01-gke-01/customers/customer201/products"
mkdir -p "${product_root}"
printf '%s\n' 'customer: customer201' >"${product_root}/product-a.yaml"
printf '%s\n' 'customer: customer201' >"${product_root}/product-b.yaml"
applications="$("${repo_root}/scripts/pipeline/derive-customer-applications.sh" uat uat-r01-c01-gke-01 customer201 "${application_fixture}")"
[[ "${applications}" == $'customer201-product-a\ncustomer201-product-b' ]] || { echo 'error: shared-database refresh did not select every customer product application' >&2; exit 1; }
grep -Fq 'smoke_path="${ROLLOUT_SMOKE_PATH:-/${product}/api/health}"' "${repo_root}/scripts/pipeline/verify-gitops-rollout.sh" || { echo 'error: rollout smoke path is not product-specific' >&2; exit 1; }

ruby "${repo_root}/scripts/pipeline/validate-operation-request.rb" onboarding \
  "${repo_root}/automation/requests/onboarding/customer201.example.yaml" >/dev/null
ruby "${repo_root}/scripts/pipeline/validate-operation-request.rb" data-refresh \
  "${repo_root}/automation/requests/data-refresh/customer201.example.yaml" >/dev/null

echo 'Protected pipeline runtime-interface allow and deny checks passed.'
