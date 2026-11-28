# Helm checkpoint

Owner: `/root/helm_agent`

- Completed work: complete. Implemented the shared library and thin namespaced product chart, strict values schema, digest-only images, Karpenter application scheduling, optional HPA/PDB/ServiceMonitor/Argo PreSync migration, five-layer values, and distinct customer201/customer202 examples. The coordinator accepted `docs/interfaces/helm-gitops-pipeline.md`.
- Files changed: `helm/README.md`, `helm/contract.yaml`, `helm/verify.sh`; `helm/charts/platform-library/Chart.yaml`, `helm/charts/platform-library/templates/_helpers.tpl`; `helm/charts/product-backend/Chart.yaml`, `Chart.lock`, `charts/platform-library-0.1.0.tgz`, `values.yaml`, `values.schema.json`, and every file in `templates/`; all six files in `helm/examples/product-a/`; `docs/workstreams/helm.md`.
- Checks/results: `bash helm/verify.sh` passed: dependency build, lint/schema validation and render for both customers, distinct version/config/digest checks, Karpenter selector check, and negative unknown/mutable-value cases. `bash -n helm/verify.sh`, both direct chart lints, the namespace-guard negative test, and deferred-control/template audit also passed.
- Blockers: none locally. CRD admission and real Secret/service dependencies require an authenticated workload cluster and remain environment checks.
- Next action: finished; consumers use the accepted contract and must request revalidation if it changes.

## H3 service-name correction (2026-11-25)

- Completed work: resumed per repository protocol; reproduced the review mismatch between rendered Service `customer201-product-a-product-backend` and GitOps route target `customer201-product-a`.
- Files changed: `docs/workstreams/helm.md` only at this checkpoint.
- Checks/results: static comparison of the Helm fullname helper, accepted release contract, Argo release name, and both VirtualService destinations confirms H3.
- Blockers: none; GitOps is a consumer and remains read-only to this worker.
- Next action: make workload names exactly equal to `<customer>-<product>`, publish contract v2 service DNS fields, and re-run all Helm positive and negative checks.

- Completed work: H3 Helm fix implemented. Contract v2 makes the Argo release name the exact Service/Deployment/HPA/PDB/default-ServiceAccount name; suffixed resources use deterministic 63-character-safe names. Removed `fullnameOverride`; added release/placement equality guards and explicit Service DNS handoff.
- Files changed: `helm/charts/platform-library/Chart.yaml`, `helm/charts/platform-library/templates/_helpers.tpl`, `helm/charts/product-backend/Chart.yaml`, `Chart.lock`, vendored `charts/platform-library-0.1.1.tgz`, `values.yaml`, `values.schema.json`, `templates/validate.yaml`, `templates/configmap.yaml`, `templates/deployment.yaml`, `templates/migration-job.yaml`, `helm/contract.yaml`, `helm/README.md`, `helm/verify.sh`, and this checkpoint.
- Checks/results: `helm dependency update --skip-refresh helm/charts/product-backend` passed; `bash helm/verify.sh` passed for both customers, including exact Service names/namespaces, distinct version/config/digest, Karpenter scheduling, legacy-name absence, strict-schema negatives, mutable-digest negative, and wrong-release negative. Direct customer201 render now emits Service `customer201-product-a` in `customer201` on port 80.
- Blockers: none locally; GitOps must consume contract v2 and independently revalidate its VirtualService targets.
- Next action: complete; coordinator accepted Helm contract v2. GitOps/reviewer revalidation owns the remaining cross-render confirmation.
