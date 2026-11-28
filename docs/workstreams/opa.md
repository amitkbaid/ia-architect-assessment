# OPA checkpoint

Owner: `/root/opa_agent`

- Status: completed; the coordinator accepted the handoff on 2026-11-24.
- Completed work: implemented the accepted Terraform-plan guardrail package,
  native unit tests, deny-aware evaluator, policy usage guide, and sanitized
  allow/deny/unknown Terraform-plan fixtures. Reconciled selectors with the
  current Terraform resource names and handed exact validation commands to the
  coordinator for the Pipeline owner.
- Files changed: `policy/guardrails.rego`, `policy/guardrails_test.rego`,
  `policy/bin/evaluate.sh`, `policy/README.md`,
  `policy/fixtures/allow.json`, `policy/fixtures/deny.json`, and
  `policy/fixtures/unknown.json`; this checkpoint is also worker-owned.
- Checks/results: `bash -n policy/bin/evaluate.sh` passed; all three fixtures
  passed `python3 -m json.tool`; a credential-pattern scan returned no matches;
  the executable bit is set; all accepted policy identifiers appear in policy
  and test coverage; the evaluator returned its documented exit 127 when OPA
  was unavailable.
- Blockers: local `opa` and `regal` executables are unavailable; this affects
  native Rego compile/test execution. Docker is installed, but its daemon is
  not running and no safe cached OPA runtime is available.
- Next action: Pipeline runs `opa test policy/guardrails.rego
  policy/guardrails_test.rego --verbose`, then verifies allow exits zero and
  deny/unknown exit non-zero through `policy/bin/evaluate.sh`.

## 2026-11-25 accepted P1 rework

- Status: completed; both accepted policy-gate defects are fixed and verified
  with workflow-pinned official OPA v1.9.0.
- Completed work: reread repository rules, OPA plan scope, this checkpoint,
  and the accepted Terraform-to-OPA contract; inspected the current policy and
  pipeline invocations without editing pipeline-owned paths.
- Checks/results: validator evidence shows unit-test parsing fails at
  `count(deny with input as allow_plan)` and the evaluator incorrectly returns
  zero for deny and unknown fixtures because `--fail` treats defined `false`
  as a successful query result.
- Fixes: the allow unit test now binds `deny with input as allow_plan` before
  counting it, which is valid Rego v1 syntax. The evaluator now queries
  `deny[_]` with `--fail-defined`, so any non-empty deny set exits non-zero;
  the prior Boolean query with `--fail` returned zero for defined `false`.
- Files changed: `policy/guardrails_test.rego`,
  `policy/bin/evaluate.sh`, and OPA formatting in `policy/guardrails.rego`;
  this worker checkpoint records the rework.
- Checks/results: official OPA v1.9.0 reports `PASS: 3/3`; the allow fixture
  exits zero; deny and unknown fixtures each exit 1; `opa fmt --fail` passes;
  `scripts/ci/validate-policy.sh` passes; shell syntax and all fixture JSON
  parsing pass. The temporary official binary is under `/tmp`, not the repo.
- Blockers: none. No GCP access was used or required.
- Next action: coordinator records a replacement baseline snapshot and sends
  this material policy fix for affected independent re-review.
