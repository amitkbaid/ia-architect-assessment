# GKE cell and ring architecture

This diagram separates repository implementation from behavior that still requires an authenticated GCP environment. The repository defines twelve workload-cluster placements: one dev, one stage, two UAT, and eight production clusters. Production uses `ring-01` through `ring-04`, with two cells in each ring. No cluster, controller, runner, or workload shown here was created by the local checks.

```mermaid
flowchart TB
  subgraph legend["Legend"]
    direction LR
    legend_impl["Checked-in desired state / locally checked"]
    legend_runtime["Runtime or GCP behavior / not cloud-verified"]
    legend_prereq["External prerequisite / supplied outside repository"]
    legend_deferred["Deferred control / not implemented"]
  end

  engineer["Platform engineer"]
  repo["Protected Git repository<br/>Terraform + GitOps + Helm + pipeline scripts"]
  engineer -->|"reviewed commit"| repo

  initial_runner["Initial protected self-hosted runner<br/>GitHub environment approvals + repository variables"]
  arc_secret["Protected runner-system/arc-github-app Secret<br/>secret delivery is external to this repository"]
  github_protection["External GitHub controls<br/>protected main branch + five named environments"]

  subgraph organization["GCP organization boundary"]
    direction TB

    subgraph network_project["Shared VPC host project — acme-network-example in examples"]
      direction LR
      network_code["Terraform desired state<br/>VPC platform-shared<br/>subnets platform-shared-{platform,dev,stage,uat,prod}<br/>secondary pod/service ranges + Cloud Router/NAT"]
      dns_code["Terraform desired state<br/>public zone product-a-example-com<br/>private zone platform-internal"]
      network_runtime["GCP network, NAT, zones, routes,<br/>firewalls and service-project attachment"]
      network_code -.->|"plan/apply required"| network_runtime
      dns_code -.->|"plan/apply required"| network_runtime
    end

    subgraph platform_project["Platform service project — acme-platform-example in examples"]
      direction TB
      platform_tf["Terraform desired state<br/>platform GKE Standard<br/>private nodes + restricted public control plane<br/>managed pool karpenter-bootstrap"]
      bootstrap_code["Automatic post-merge artifacts<br/>.github/workflows/platform-rollout.yml<br/>scripts/pipeline/bootstrap-platform.sh"]
      wif_code["Terraform purpose-scoped GitHub WIF<br/>six subjects: PR terraform-plan; main terraform-apply,<br/>packer-image-build, platform-bootstrap,<br/>ansible-nonproduction, ansible-production<br/>exact repository + allowed ref + workflow + environment sub<br/>no repository-wide principalSet binding"]
      platform_runtime["Platform GKE and managed bootstrap pool<br/>existence not cloud-verified"]
      bootstrap_runtime["Protected bootstrap execution<br/>not run locally"]
      wif_runtime["Short-lived OIDC/WIF token exchange<br/>CEL evaluation + IAM propagation<br/>not authenticated or cloud-verified"]

      kcc_code["Bootstrap instructions<br/>install Config Connector 1.129.0 once<br/>on platform GKE in namespaced mode"]
      kcc_context_code["Checked-in context renderer<br/>derives every cell + dev/stage/UAT/prod edge namespace<br/>from GitOps destinations and exact Terraform project/GSA<br/>rejects absent or ambiguous environment mappings"]
      kcc_runtime["Central Config Connector operator/controller<br/>one installation on platform GKE<br/>contexts such as kcc-prod-r01-c01 and kcc-edge-prod"]

      argo_code["Bootstrap instructions<br/>Argo CD chart 7.8.13 / app v2.13.3<br/>register platform + 12 workload clusters<br/>seed root Application"]
      interface_code["Live interface scripts<br/>authenticated Terraform JSON → metadata<br/>bootstrap-owned Argo cluster Secret labels/annotations<br/>synthetic ConfigMaps are fixture-only"]
      argo_runtime["Central Argo CD reconciliation<br/>cluster registration and ApplicationSets<br/>not executed against clusters"]

      runner_code["GitOps desired state<br/>Actions Runner Controller 0.23.7<br/>isolated terraform/bootstrap, packer/vpc-connected,<br/>ansible/nonproduction, ansible/production,<br/>and general-ci runner labels"]
      runner_runtime["Ephemeral runner pods on Karpenter capacity<br/>identity federation and private reachability<br/>not cluster-verified"]

      platform_tf -.->|"Terraform apply required"| platform_runtime
      wif_code -.->|"Terraform apply + token exchange required"| wif_runtime
      bootstrap_code -.->|"protected workflow"| bootstrap_runtime
      bootstrap_runtime -.-> kcc_runtime
      bootstrap_runtime -.-> argo_runtime
      kcc_code --> bootstrap_code
      kcc_context_code --> bootstrap_code
      argo_code --> bootstrap_code
      interface_code --> bootstrap_code
      runner_code -.->|"Argo reconciliation required"| runner_runtime
      arc_secret --> runner_runtime
    end

    subgraph environment_projects["Dev, stage, UAT, and production service projects"]
      direction TB
      cluster_tf["Terraform desired state<br/>12 GKE Standard cell roots<br/>private nodes + public authorized control planes<br/>one tainted karpenter-bootstrap pool per cluster"]
      cluster_runtime["Twelve workload GKE clusters and bootstrap pools<br/>creation not cloud-verified"]
      placements["GitOps cluster references<br/>dev-r01-c01-gke-01<br/>stage-r01-c01-gke-01<br/>uat-r01-c01-gke-01 + uat-r01-c02-gke-01<br/>8 production IDs listed by ring below"]

      subgraph prod_rings["Production desired-state placement"]
        direction TB
        ring01["ring-01<br/>cell-01 prod-r01-c01-gke-01<br/>cell-02 prod-r01-c02-gke-01"]
        ring02["ring-02<br/>cell-03 prod-r02-c03-gke-01<br/>cell-04 prod-r02-c04-gke-01"]
        ring03["ring-03<br/>cell-05 prod-r03-c05-gke-01<br/>cell-06 prod-r03-c06-gke-01"]
        ring04["ring-04<br/>cell-07 prod-r04-c07-gke-01<br/>cell-08 prod-r04-c08-gke-01"]
      end

      karpenter_identity["Terraform identity contract per cluster<br/>KSA karpenter-system/karpenter → dedicated controller GSA<br/>distinct node GSA → GCENodeClass serviceAccount"]
      karpenter_code["GitOps desired state<br/>Karpenter chart 0.8.3 on karpenter-bootstrap<br/>application GCENodeClass<br/>application-on-demand NodePool with bounded disruption"]
      karpenter_runtime["Karpenter controller scheduling and node provisioning<br/>Workload Identity and disruption behavior<br/>not cluster/GCP-verified"]

      customer_code["GitOps + Helm desired state in prod cell-01<br/>customer201 and customer202 namespaces<br/>ResourceQuota/LimitRange<br/>one exact customer-product release per namespace"]
      customer_runtime["Rendered Services and application pods<br/>on Karpenter-managed nodes<br/>not deployed to a cluster"]

      cluster_tf -.->|"Terraform apply required"| cluster_runtime
      placements --> prod_rings
      karpenter_identity --> karpenter_code
      karpenter_code -.->|"Argo + CRD admission required"| karpenter_runtime
      customer_code -.->|"Argo + Helm reconciliation required"| customer_runtime
    end
  end

  repo --> bootstrap_code
  repo --> cluster_tf
  repo --> placements
  repo --> karpenter_code
  repo --> customer_code
  initial_runner --> bootstrap_runtime
  github_protection -.-> wif_runtime
  wif_runtime -.-> bootstrap_runtime
  argo_runtime -.->|"pull-based reconciliation"| karpenter_runtime
  argo_runtime -.->|"pull-based reconciliation"| customer_runtime
  network_runtime -.->|"Shared VPC attachment"| platform_runtime
  network_runtime -.->|"environment subnets"| cluster_runtime

  central_kcc_note["Ownership boundary<br/>Config Connector runs only on platform GKE;<br/>workload clusters receive Karpenter, mesh,<br/>ExternalDNS, and product workloads—not KCC"]
  kcc_code --> central_kcc_note

  deferred_security["Deferred controls<br/>request authentication, Cloud Armor,<br/>workload mTLS/authz, application sidecar injection,<br/>NetworkPolicy enforcement, production secret sealing"]
  deferred_security -.-> customer_code

  classDef implemented fill:#e8f1ff,stroke:#2563eb,color:#172554,stroke-width:2px;
  classDef runtime fill:#fff7ed,stroke:#ea580c,color:#431407,stroke-width:2px,stroke-dasharray:6 3;
  classDef prerequisite fill:#fefce8,stroke:#ca8a04,color:#422006,stroke-width:2px,stroke-dasharray:2 3;
  classDef deferred fill:#f5f3ff,stroke:#7c3aed,color:#2e1065,stroke-width:2px,stroke-dasharray:8 4;
  class legend_impl,repo,network_code,dns_code,platform_tf,bootstrap_code,wif_code,kcc_code,kcc_context_code,argo_code,interface_code,runner_code,cluster_tf,placements,ring01,ring02,ring03,ring04,karpenter_identity,karpenter_code,customer_code,central_kcc_note implemented;
  class legend_runtime,network_runtime,platform_runtime,bootstrap_runtime,wif_runtime,kcc_runtime,argo_runtime,runner_runtime,cluster_runtime,karpenter_runtime,customer_runtime runtime;
  class legend_prereq,initial_runner,arc_secret,github_protection prerequisite;
  class legend_deferred,deferred_security deferred;
```

## Evidence and boundaries

- Terraform contains the network, DNS, platform-cluster, and twelve cell-cluster desired state. Local checks used backend-disabled validation; no authenticated plan or apply was run.
- Terraform defines five purpose-scoped GitHub federation tuples. Each privileged service account accepts only its exact repository, `refs/heads/main`, workflow reference, protected environment subject, and exact `principal://.../subject/...` member; repository-wide principal-set bindings are rejected. GitHub protection, OIDC exchange, CEL evaluation, and IAM propagation remain external/cloud verification.
- The protected bootstrap workflow and script are checked in. They describe one central Config Connector installation in namespaced mode, render every cell and environment-edge context from exact Terraform outputs plus GitOps destinations, register clusters, and seed Argo CD. The renderer fails closed on missing or ambiguous environment identity mappings. The workflow has not been executed.
- Config Connector is not installed in workload clusters. Its platform-cluster contexts reconcile cell Cloud Run and environment-edge objects into the corresponding environment projects.
- Live ApplicationSets are driven by metadata rendered from authenticated Terraform outputs and merged into bootstrap-owned Argo cluster Secrets. Checked-in synthetic interface values and ConfigMap-shaped renderer output are test fixtures, not deployment inputs.
- GitOps contains Karpenter, mesh, runner-pool, customer-baseline, and Helm Application desired state. Local rendering does not prove CRD admission, Workload Identity, node provisioning, runner startup, or workload health.
- The first bootstrap needs a protected self-hosted runner before the GitOps-managed runner pool can exist. Actions Runner Controller also requires the externally supplied `runner-system/arc-github-app` Secret.
- The checked-in Karpenter capacity class is on-demand only. Optional spot and premium-dedicated capacity remain architecture extensions, not current manifests.
