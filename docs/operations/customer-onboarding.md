# Customer onboarding

This runbook uses synthetic `customer201` and Product A. Customer placement is GitOps-owned; ordinary onboarding does not run Terraform unless a new cell/cluster or other capacity is required.

## Preconditions

- The target environment/ring/cell/cluster exists and has capacity.
- The cluster is registered with Argo CD and carries the accepted environment/ring/cell/cluster-ID/role labels.
- For production public routing, the protected edge bootstrap has completed both phases: the Config Connector address is Ready, the status-derived address passed validation, and the edge owner carries `edge-address-ready=true`. No operator-provided IP is accepted.
- The product version, immutable image digest, chart version, and configuration version are approved.
- A protected runner can inject database credentials at runtime. No secret value is committed.

## Placement declaration

Create the customer only in environments it needs. Lower-environment deployments are on demand; production placement does not automatically create dev, stage, and UAT releases.

The hierarchy is:

```text
gitops/environments/<environment>/rings/<ring>/cells/<cell>/
  clusters/<cluster-id>/
    customers/customer201/
      baseline/
      products/product-a/
```

The customer baseline owns namespace-level quota/limit configuration and product applications. The product declaration selects the five value layers:

```text
product -> environment -> ring -> cell -> customer-product
```

CI must reject a customer declared more than once in the same environment, invalid placement labels, a cell beyond its capacity policy, mutable images, or an unapproved value.

## Database onboarding request

Add one strict request under `automation/requests/onboarding/` in the same PR
as the customer placement. Copy the synthetic
`customer201.example.yaml`, rename it to a `.yaml` request, and replace only
the documented identifiers. `password_secret` names an existing Secret
Manager secret; its value never enters Git. The validator accepts no extra
keys. The merge workflow confirms exactly one matching placement and constructs
this bounded Ansible input rather than accepting arbitrary extra vars:

```yaml
postgresql_customer_databases:
  - customer_id: customer201
    database: customer201
    owner: customer201_owner
    password_env: CUSTOMER_DATABASE_PASSWORD
    schemas: [product_a]
```

The `database-runtime` job in `.github/workflows/platform-rollout.yml` reads
the password using short-lived identity and injects the job-scoped
`CUSTOMER_DATABASE_PASSWORD` value. One request identifies exactly one
customer. The wrapper sets all three
inventory selectors and limits execution to the same environment/database
cluster. Its resulting playbook call is equivalent to:

```bash
export GCP_PROJECT_ID=example-prod-service-project
export GCP_ENVIRONMENT=prod
export GCP_DB_CLUSTER=prod-postgresql
ansible-playbook -i ansible/inventories/gcp_compute.yml \
  ansible/playbooks/customer-databases.yml \
  --limit 'env_prod:&db_cluster_prod_postgresql' \
  --extra-vars @/runner/job-scoped-extra-vars.json
```

This command is an implementation detail run by CI, not a workstation step.
The playbook queries `pg_is_in_recovery()` and changes only the single
discovered writable node. Product schema migration remains a product release
responsibility, not base-database Ansible. Local pipeline tests cover accepted
inputs and reject malformed identifiers, missing passwords, and mismatched
confirmations; cloud execution remains unverified in this repository.

## Reconciliation sequence

After review and merge:

1. Merge to `main` automatically classifies the placement and onboarding request.
2. Argo CD discovers the customer/product declaration for the registered cluster.
3. The customer baseline creates/reconciles the namespace and resource controls.
4. The product Application installs one `customer201-product-a` Helm release using an immutable digest and non-secret configuration references.
5. Central Config Connector reconciles the edge and cell resources through the Terraform-derived namespaced contexts; the hostname belongs to exactly one selected Cloud Run revision cohort.
6. The protected Ansible runner idempotently creates the customer database/owner and approved schemas.
7. The final workflow job verifies Argo sync/health, GKE workloads, Cloud Run revision traffic, and the merged root revision; any failure fails the rollout gate.

The repository example pins customer201 Product A to release `4.2.0`, an immutable synthetic digest, and configuration `customer201-config-v7`. Customer202 uses release `4.1.3`, another digest, and distinct configuration, demonstrating independent versioning in the same cell.

## Acceptance evidence

- Customer appears at most once in each environment.
- Customer namespace and product release name match the contract.
- Hostname maps to exactly one environment/cell/product/tag cohort.
- Image is a full digest; chart and configuration versions are explicit.
- Database secret value appears only in the protected job environment.
- No Terraform plan is required unless onboarding exceeds existing capacity.
