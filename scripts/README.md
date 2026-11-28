# Validation and protected pipeline commands

Run all locally available checks from the repository root:

```bash
scripts/validate.sh
```

Missing optional tools are reported as skips locally. Public CI sets
`CI_STRICT_TOOLS=1` and installs every required tool, so a missing validator is
a failure. Set `CI_TERRAFORM_VALIDATE=1` locally to initialize every Terraform
module/root with `-backend=false` and run `terraform validate`; formatting
always runs.

Scripts under `scripts/pipeline/` are entrypoints for protected workflows, not
developer convenience commands. They validate targets and accept only
short-lived runtime inputs. The PR Terraform entrypoint has no apply operation;
`authenticated-terraform-apply.sh` creates a fresh main-branch plan, evaluates
it with OPA, stores protected evidence, and applies that exact binary plan,
Packer publishes only its protected manifest handoff, and Ansible restricts
operations to the accepted runtime playbooks.

`platform-rollout.yml` is the only post-merge orchestrator. It classifies the
merged diff, applies bootstrap/identity foundations before their consumers,
builds an image when required, applies exact OPA-accepted plans, reconciles
GitOps and database operations, and runs cloud health checks. No pipeline
script is a documented manual deployment path.
