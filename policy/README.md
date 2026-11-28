# Terraform plan policy

The `terraform.guardrails` package evaluates the sanitized JSON emitted by
`terraform show -json`. It implements the accepted Terraform-to-OPA contract
without reading state, contacting GCP, or depending on unstable addresses
inside community modules.

Never commit a real binary plan or its JSON rendering. Real plan JSON may
contain sensitive values even when Terraform masks them in terminal output.

## Local commands

Run the native unit tests when OPA is available:

```bash
opa test policy/guardrails.rego policy/guardrails_test.rego --verbose
```

Evaluate a sanitized fixture. The allow fixture exits zero; deny and unknown
fixtures exit non-zero:

```bash
policy/bin/evaluate.sh policy/fixtures/allow.json
! policy/bin/evaluate.sh policy/fixtures/deny.json
! policy/bin/evaluate.sh policy/fixtures/unknown.json
```

For an authenticated pipeline, generate the plan and evaluate the same binary
plan that will later be presented for approval:

```bash
terraform plan -out=tfplan
terraform show -json tfplan > tfplan.json
policy/bin/evaluate.sh tfplan.json
```

The pipeline must keep `tfplan` and `tfplan.json` in protected, short-lived
storage and must not expose them as public CI artifacts.

## Policy result

`deny` is a set of structured objects containing `policy`, `address`, and
`message`. Mandatory values fail closed when Terraform marks them unknown.
Deletion-only changes are outside these desired-state attribute checks; a
separate approval gate should handle destructive actions.
