# Diagrams checkpoint

Owner: `/root/diagrams_agent`

- Completed work: three Mermaid diagrams drafted and structurally checked against Terraform/Packer/Ansible.
- Files changed: `docs/diagrams/gke-architecture.md`, `docs/diagrams/cloud-run-architecture.md`, `docs/diagrams/postgresql-mig-architecture.md`.
- Checks/results: graph/subgraph balance, conflict-marker, and whitespace checks passed; Mermaid CLI unavailable.
- Blockers: final GitOps/Helm naming reconciliation remains; local Mermaid renderer unavailable.
- Next action: resume after GitOps and Helm land, then reconcile names and rerun structural checks.

## Resume checkpoint — 2026-11-24

- Resumed after downstream interfaces landed; reread repository rules, implementation plan, prior checkpoint, and all accepted contracts.
- Next action: inspect final Terraform/GitOps/Helm/Ansible/Packer artifacts, reconcile the three diagrams, and rerun all available Mermaid checks.

## Completion checkpoint — 2026-11-24

- Completed work: reconciled all three diagrams with the integrated implementation and accepted contracts.
  - GKE now uses canonical `ring-01` through `ring-04`, lists all 12 workload cluster placements, distinguishes the Karpenter controller KSA/GSA from the node GSA, and marks only the checked-in on-demand capacity class as implemented.
  - Cloud Run now shows the exact v3/v4 host cohorts, cell-owned serverless NEGs/backends, the central environment edge, the bounded pre-existing GCP-managed certificate map, authenticated replacement of the documentation DNS IP from `ComputeAddress.status.address`, and internal mesh host-plus-path routing.
  - PostgreSQL now derives `postgresql_node_id` from the exact GCE managed-instance inventory name; stable labels are discovery filters only, the exact initial-primary name is runner input, and steady roles come from `pg_is_in_recovery()`.
- Files changed: `docs/diagrams/gke-architecture.md`, `docs/diagrams/cloud-run-architecture.md`, `docs/diagrams/postgresql-mig-architecture.md`, and this checkpoint.
- Checks/results:
  - Each Markdown file contains exactly one Mermaid graph and one balanced Mermaid fence pair.
  - Subgraph/end counts passed: Cloud Run `9/9`, GKE `9/9`, PostgreSQL MIG `8/8`; no duplicate explicit node/subgraph IDs were reported.
  - Conflict-marker/trailing-whitespace scan returned no findings.
  - Terraform and GitOps cluster-ID sets each contain 12 entries and `diff -u` returned status `0`.
  - Neither `mmdc` nor `mermaid` is installed, and no cached Mermaid/Puppeteer Docker image exists. An offline `npx --no-install` probe did not resolve and was terminated without installing packages, so rendered validation remains unavailable locally.
- GCP-only gaps: no live Config Connector admission/reconciliation, Certificate Manager map lookup, ExternalDNS IP replacement, Direct VPC egress, GKE Workload Identity/Karpenter provisioning, or MIG/Packer execution was attempted.
- Blockers: local Mermaid render/parse CLI unavailable; no implementation blocker remains.
- Next action: coordinator integrates the unchanged diagram filenames and records the renderer-unavailable verification gap.

## Independent-review repair resume — 2026-11-25

- Resumed for accepted finding M3 after rereading repository rules, the diagram plan entry, prior checkpoints, accepted interfaces, and active GitOps/Pipeline checkpoints.
- Scope: reconcile only the three diagram files and this checkpoint against repaired implementation artifacts; distinguish checked-in desired state, runtime/GCP-unverified behavior, external prerequisites, and deferred controls visually and textually.
- Next action: inspect the final repaired workstream artifacts and exact H1/H4-H8/M2 changes, then revise and statically verify all diagrams without cloud operations.

## Independent-review repair checkpoint — 2026-11-25

- Completed work: rewrote all three diagrams to use a shared four-category evidence legend and visually separate checked-in desired state, runtime/GCP-unverified behavior, external prerequisites, and deferred controls. Reconciled exact cluster IDs, Karpenter identities, runner labels, central Config Connector placement, Cloud Run/edge/mesh names, Helm v2 Service DNS names, immutable Packer image input, stateful MIG policy, disk identity, firewall intent, writer DNS, and Ansible operation names.
- Files changed: `docs/diagrams/gke-architecture.md`, `docs/diagrams/cloud-run-architecture.md`, `docs/diagrams/postgresql-mig-architecture.md`, and this checkpoint.
- Checks/results: each diagram contains exactly one Mermaid block; subgraph/end counts passed (`GKE 6/6`, `Cloud Run 8/8`, `PostgreSQL 8/8`); duplicate explicit node-ID check passed; conflict-marker and trailing-whitespace scan returned no findings; the 12 diagram cluster IDs exactly equal the 12 GitOps cluster-reference IDs. `mmdc` and `mermaid` remain unavailable locally, so rendered validation was not possible.
- Blocker/interface mismatch: the protected bootstrap currently creates central namespaced `ConfigConnectorContext` objects only for cell namespaces such as `kcc-prod-r01-c01`. The edge ApplicationSet targets `kcc-edge-prod`, but no checked-in bootstrap path creates that edge context. The Cloud Run diagram therefore shows it as a prerequisite, and the coordinator was notified. This is a repository interface gap, not a GCP-access blocker.
- GCP-only gaps: no controller reconciliation, Cloud Run/load-balancer/DNS request path, Direct VPC egress, GKE/Karpenter provisioning, Packer build, MIG creation, PostgreSQL replication, writer-DNS update, or failover was cloud-executed.
- Next action: after the coordinator accepts or repairs the edge-context mechanism, reconcile that single evidence classification, rerun structural checks, and publish the exact handoff.

## Independent-review repair completion — 2026-11-25

- **Status:** completed locally.
- **Completed work:** consumed the final GitOps and Pipeline handoffs and closed accepted finding M3 across the three diagrams. Every diagram now has visually distinct evidence classes for checked-in desired state, runtime/GCP-unverified behavior, external prerequisites, and deferred controls. Central Config Connector is shown exactly once on platform GKE; its checked-in renderer derives every cell context plus `kcc-edge-{dev,stage,uat,prod}` from exact Terraform project/GSA outputs and GitOps destinations, while actual admission/reconciliation remains unverified. The MIG diagram now includes the protected `customer-onboard` operation, environment-isolated runner labels, exact confirmation, single-writer discovery, and protected environment-only password handoff.
- **Owned files changed:** `docs/diagrams/gke-architecture.md`, `docs/diagrams/cloud-run-architecture.md`, `docs/diagrams/postgresql-mig-architecture.md`, `docs/workstreams/diagrams.md`.
- **Interfaces consumed:** final Terraform H1/H4-H8/M2 repairs; Terraform-to-GitOps/Helm v2; Helm Service DNS contract v2; immutable Packer image/runtime contract; Ansible lifecycle and `customer-onboard` handoff; Pipeline live Argo cluster-Secret metadata, central KCC context renderer, and protected runner operations. No interface was changed by Diagrams.
- **Verification:** all three files contain one Mermaid block. Subgraph/end checks passed (`GKE 6/6`, `Cloud Run 8/8`, PostgreSQL `8/8`) with no duplicate explicit node IDs. The diagram and GitOps cluster-ID sets match exactly (`12/12`). Exact contract-token checks passed for 7 GKE, 9 Cloud Run, and 8 PostgreSQL names/values. `ruby scripts/ci/validate-kcc-contexts.rb` passed cell/edge coverage and ambiguity rejection. `bash scripts/ci/validate-pipeline.sh` passed all five protected operation handoffs, negative cases, and KCC validation. Conflict-marker/trailing-whitespace scan returned no findings.
- **Blockers:** no implementation blocker. `mmdc` and `mermaid` are unavailable locally, so an actual Mermaid render/parse remains unavailable.
- **GCP-only verification:** no controller installation/reconciliation, cluster registration, Cloud Run/load-balancer/DNS request path, Direct VPC egress, GKE/Karpenter provisioning, image build, MIG creation, PostgreSQL runtime configuration, customer database creation, replication, DNS update, or failover was executed.
- **Handoff:** coordinator can integrate the unchanged three diagram paths. Their labels and notes must remain evidence-aware; orange dashed flows are architecture/runtime expectations, not claims of successful cloud execution.

## Residual R1-R4 reconciliation — 2026-11-26

- **Status:** completed locally.
- **Completed work:** reconciled the final residual identity, edge, and database-operation repairs without changing diagram ownership or filenames. GKE now shows the five exact-purpose GitHub WIF subjects, exact repository/main/workflow/environment claims, exact-subject principals, external GitHub protection, and cloud-unverified token/CEL/IAM behavior. Cloud Run now shows the fail-closed two-phase edge path: certificate-map-reference-only operator input, deterministic phase-one owner with `edge-address-ready=false`, infrastructure reconciliation, protected Ready/`.status.address` read, validated phase-two metadata merge, and DNS selection only at `edge-address-ready=true`. PostgreSQL now shows the exact target-bound `PROMOTE:<db-cluster>:<target-managed-instance>` contract, purpose-scoped Packer/Ansible subjects without claiming Ansible GitHub token exchange, and the recorded pinned native Ansible syntax/lint pass. Stale fixed certificate-map and DNS-address replacement claims were removed. No individual workflow action is depicted, so action version pins are not duplicated in the diagrams.
- **Owned files changed:** `docs/diagrams/gke-architecture.md`, `docs/diagrams/cloud-run-architecture.md`, `docs/diagrams/postgresql-mig-architecture.md`, and `docs/workstreams/diagrams.md`.
- **Interfaces consumed:** Terraform `github_workload_identity_subjects` with five exact purpose keys and claim fields; GitOps/Pipeline two-phase edge labels and metadata; exact `ComputeAddress/prod-products.status.address` protected handoff; Ansible target-bound failover confirmation and strict native verification result. Diagrams produced no interface change.
- **Verification:** each diagram contains exactly one Mermaid block; subgraph/end checks passed (`GKE 6/6`, `Cloud Run 8/8`, PostgreSQL `8/8`) with unique explicit node IDs. Diagram and GitOps cluster IDs match exactly (`12/12`). Residual exact-token checks passed (`GKE 9`, Cloud Run `8`, PostgreSQL `8`). `ruby scripts/ci/validate-wif-boundaries.rb`, `ruby scripts/ci/validate-edge-bootstrap.rb`, `ruby scripts/ci/validate-actions-pins.rb`, `bash scripts/ci/validate-pipeline.sh`, `ruby ansible/tests/verify_contracts.rb`, and `bash gitops/verify.sh` all passed. Stale diagram scan found no documentation address, fixed `prod-products-managed` reference, or address-replacement instruction. Conflict-marker/trailing-whitespace scan returned no findings.
- **Blockers:** no implementation blocker. Neither `mmdc` nor `mermaid` is installed, so rendered Mermaid parsing remains unavailable locally. `ansible-lint` is not in the current PATH; the diagram consumes the Ansible owner's recorded exact pinned run (`ansible-core 2.17.7`, eight syntax checks, `ansible-lint 24.10.0`, 44 files, zero failures/warnings) rather than claiming it was rerun here.
- **Cloud-only verification:** GitHub protection and OIDC exchange, Google CEL/IAM propagation, protected bootstrap phases, certificate-map lookup, Config Connector Ready/status publication, Argo Secret metadata merge, DNS reconciliation, traffic routing, dynamic GCE inventory, and PostgreSQL failover were not executed.
- **Handoff:** the coordinator can snapshot the unchanged three diagram paths. Blue nodes are locally inspected artifacts/evidence; orange dashed nodes and edges remain explicitly unexecuted protected/cloud behavior; yellow nodes remain external prerequisites; purple nodes remain deferred controls.
