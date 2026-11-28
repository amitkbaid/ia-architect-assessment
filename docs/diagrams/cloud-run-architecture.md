# Cloud Run frontend and cell routing architecture

This diagram distinguishes checked-in Terraform/GitOps desired state from the public request path that still needs authenticated reconciliation and a cloud smoke test. The example expands the two Product A revision-tag cohorts in production `ring-01/cell-01`. No load balancer, Cloud Run revision, DNS record, or mesh route was created or exercised by local validation.

```mermaid
flowchart TB
  subgraph legend["Legend"]
    direction LR
    legend_impl["Checked-in desired state / locally rendered"]
    legend_runtime["Runtime or GCP behavior / not cloud-verified"]
    legend_prereq["External prerequisite / must already exist"]
    legend_deferred["Deferred control / not implemented"]
  end

  repo["Protected repository<br/>Terraform outputs + GitOps manifests + renderers"]
  customer["Customer browser<br/>customer001 / customer002 / customer201 / customer202<br/>under *.product-a.example.com"]

  subgraph organization["GCP organization boundary"]
    direction TB

    subgraph network_project["Shared VPC host project — acme-network-example in examples"]
      direction TB
      network_code["Terraform desired state<br/>VPC platform-shared<br/>prod subnet platform-shared-prod<br/>Cloud Router/NAT"]
      zones_code["Terraform desired state<br/>public zone product-a-example-com<br/>private zone platform-internal<br/>Shared-VPC private visibility"]
      network_runtime["VPC, routes, authoritative zones,<br/>public delegation and private resolution"]
      network_code -.->|"apply required"| network_runtime
      zones_code -.->|"apply + public NS delegation required"| network_runtime
    end

    subgraph platform_project["Platform service project / central platform GKE"]
      direction TB
      central_kcc_code["Bootstrap desired state<br/>Config Connector 1.129.0 installed once<br/>namespaced mode on platform GKE"]
      context_renderer["Checked-in bootstrap context renderer<br/>kcc-prod-r01-c01 + kcc-edge-prod<br/>exact project/GSA from Terraform outputs<br/>GitOps destination coverage + ambiguity checks"]
      central_kcc_runtime["Config Connector admission and GCP reconciliation<br/>not executed or cloud-verified"]

      bootstrap_wif_code["Purpose-scoped platform-bootstrap WIF<br/>exact environment subject + main ref<br/>exact platform-rollout.yml workflow ref<br/>bound only to bootstrap-runner GSA"]
      bootstrap_wif_runtime["Protected GitHub OIDC/WIF exchange<br/>CEL evaluation + GCP IAM propagation<br/>not authenticated or cloud-verified"]

      phase1_code["Checked-in phase-one gate<br/>operator input accepts certificate_map_ref only<br/>deterministic prod edge owner<br/>edge-address-ready=false selects infrastructure only"]
      phase1_runtime["Protected phase-one execution<br/>describe exact certificate map, merge metadata,<br/>seed infrastructure ApplicationSet<br/>not executed"]
      status_runtime["Protected status handoff<br/>wait for ComputeAddress/prod-products Ready<br/>read exact .status.address<br/>not executed"]
      phase2_code["Checked-in phase-two gate<br/>validate status-derived deployable public IPv4<br/>merge same Argo cluster Secret metadata<br/>edge-address-ready=true selects DNS only"]
      phase2_runtime["Protected phase-two metadata merge<br/>and DNS ApplicationSet generation<br/>not executed"]

      public_dns_code["GitOps desired state<br/>platform ExternalDNS 1.15.2 / CRD source<br/>DNSEndpoint target patched only from<br/>status-derived edge-load-balancer-ip metadata"]
      public_dns_runtime["Wildcard A-record reconciliation<br/>not executed or cloud-verified"]

      central_kcc_code -.-> central_kcc_runtime
      context_renderer -.-> central_kcc_runtime
      bootstrap_wif_code -.-> bootstrap_wif_runtime
      phase1_code -.-> phase1_runtime
      phase2_code -.-> phase2_runtime
      public_dns_code -.-> public_dns_runtime
    end

    subgraph prod_project["Production service project — acme-prod-example shape"]
      direction TB

      subgraph edge_code["Phase-one production edge infrastructure desired state"]
        direction LR
        address_code["ComputeAddress<br/>prod-products"]
        forwarding_code["ComputeForwardingRule<br/>prod-products-https / TCP 443"]
        proxy_code["ComputeTargetHTTPSProxy<br/>prod-products"]
        urlmap_code["ComputeURLMap prod-products<br/>host cohorts + reject default"]
        reject_code["Default chain<br/>prod-reject-unknown-host<br/>RunService + serverless NEG + backend"]
        address_code --> forwarding_code --> proxy_code --> urlmap_code
        urlmap_code --> reject_code
      end

      subgraph cell_code["ring-01 / cell-01 desired state — central KCC context kcc-prod-r01-c01"]
        direction TB
        run_code["RunService prod-r01-c01-product-a<br/>runtime SA cloud-run-runtime<br/>Direct VPC self-links injected from Terraform<br/>concurrency 40 / max instances 20"]

        cohort_v3["v3 cohort desired state<br/>hosts customer001, customer002, customer201<br/>backend + serverless NEG prod-r01-c01-product-a-v3<br/>NEG target service tag v3"]
        cohort_v4["v4 cohort desired state<br/>host customer202<br/>backend + serverless NEG prod-r01-c01-product-a-v4<br/>NEG target service tag v4"]
        revision_v3["Retained revision reference<br/>prod-r01-c01-product-a-v3-a1b1<br/>tag v3 / zero default traffic"]
        revision_v4["Declared revision<br/>prod-r01-c01-product-a-v4-a2b2<br/>tag v4 / immutable image digest"]
        cohort_v3 --> revision_v3
        cohort_v4 --> revision_v4
        revision_v3 --> run_code
        revision_v4 --> run_code
      end

      subgraph gke_code["prod-r01-c01-gke-01 workload desired state"]
        direction TB
        mesh_charts["Argo desired state<br/>Istio base + istiod + gateway charts 1.32.0<br/>cell-gateway pods on Karpenter application capacity"]
        gateway_code["Internal LoadBalancer Service cell-gateway<br/>Gateway cell-internal<br/>selector asm-ingress: cell-gateway"]
        private_dns_code["Workload-cluster ExternalDNS 1.15.2<br/>service source + private-zone filters<br/>gateway name mesh-gateway.cell-01.prod.platform.internal."]
        routes_code["VirtualServices<br/>original public customer Host<br/>path prefix /product-a/api"]
        helm_code["Helm contract v2 Services<br/>customer201-product-a.customer201.svc.cluster.local<br/>customer202-product-a.customer202.svc.cluster.local<br/>port 80"]
        mesh_charts --> gateway_code
        gateway_code --> routes_code --> helm_code
        private_dns_code --> gateway_code
      end

      public_edge_runtime["External HTTPS load balancer request path<br/>certificate activation + host routing<br/>not smoke-tested"]
      cloud_run_runtime["Cloud Run tagged revision invocation<br/>allUsers invoker + tenant derived from public Host<br/>not cloud-tested"]
      direct_vpc_runtime["Direct VPC egress through platform-shared-prod<br/>private DNS lookup + internal LB reachability<br/>not cloud-tested"]
      mesh_runtime["Gateway host/path match and Helm Service delivery<br/>CRD admission, pods, ILB, DNS and route health<br/>not cluster-tested"]
    end
  end

  repo --> network_code
  repo --> zones_code
  repo --> central_kcc_code
  repo --> context_renderer
  repo --> bootstrap_wif_code
  repo --> phase1_code
  repo --> phase2_code
  repo --> public_dns_code
  repo --> edge_code
  repo --> cell_code
  repo --> gke_code

  bootstrap_wif_runtime -.-> phase1_runtime
  phase1_runtime -.->|"merge owner/readiness metadata"| central_kcc_runtime
  central_kcc_runtime -.->|"would reconcile phase-one infrastructure"| edge_code
  central_kcc_runtime -.->|"would reconcile"| cell_code
  address_code -.->|"Ready condition + status.address"| status_runtime
  status_runtime -.-> phase2_runtime
  phase2_runtime -.->|"address-ready selector enables DNS app"| public_dns_runtime
  public_dns_runtime -.->|"wildcard resolves to reserved IP"| public_edge_runtime
  edge_code -.-> public_edge_runtime
  customer -.->|"HTTPS request"| public_edge_runtime
  public_edge_runtime -.->|"host cohort → backend → serverless NEG"| cloud_run_runtime
  cell_code -.-> cloud_run_runtime
  cloud_run_runtime -.->|"original Host + /product-a/api"| direct_vpc_runtime
  network_runtime -.-> direct_vpc_runtime
  gke_code -.-> mesh_runtime
  direct_vpc_runtime -.-> mesh_runtime

  certificate_map["Only operator-supplied edge prerequisite<br/>full Certificate Manager map reference<br/>in the production edge project<br/>active GCP-managed wildcard certificate"]
  github_protection["External bootstrap prerequisite<br/>protected main + platform-bootstrap environment"]
  public_delegation["External prerequisite<br/>registrar/parent-zone NS delegation<br/>for product-a.example.com."]
  retained_revision["Deployment prerequisite<br/>v3 retained revision/tag must exist before<br/>steady-state v3/v4 cohort reconciliation"]
  immutable_images["External artifact prerequisite<br/>pinned frontend and reject-service image digests<br/>must exist in Artifact Registry"]
  certificate_map --> proxy_code
  certificate_map -.-> phase1_runtime
  github_protection -.-> bootstrap_wif_runtime
  public_delegation --> network_runtime
  retained_revision --> revision_v3
  immutable_images --> run_code
  immutable_images --> reject_code

  deferred_security["Deferred controls<br/>request authentication, Cloud Armor,<br/>workload mTLS/authz, application sidecar injection,<br/>NetworkPolicy enforcement, production secret lifecycle"]
  deferred_security -.-> cloud_run_runtime
  deferred_security -.-> mesh_runtime

  classDef implemented fill:#e8f1ff,stroke:#2563eb,color:#172554,stroke-width:2px;
  classDef runtime fill:#fff7ed,stroke:#ea580c,color:#431407,stroke-width:2px,stroke-dasharray:6 3;
  classDef prerequisite fill:#fefce8,stroke:#ca8a04,color:#422006,stroke-width:2px,stroke-dasharray:2 3;
  classDef deferred fill:#f5f3ff,stroke:#7c3aed,color:#2e1065,stroke-width:2px,stroke-dasharray:8 4;
  class legend_impl,repo,network_code,zones_code,central_kcc_code,context_renderer,bootstrap_wif_code,phase1_code,phase2_code,public_dns_code,address_code,forwarding_code,proxy_code,urlmap_code,reject_code,run_code,cohort_v3,cohort_v4,revision_v3,revision_v4,mesh_charts,gateway_code,private_dns_code,routes_code,helm_code implemented;
  class legend_runtime,network_runtime,central_kcc_runtime,bootstrap_wif_runtime,phase1_runtime,status_runtime,phase2_runtime,public_dns_runtime,public_edge_runtime,cloud_run_runtime,direct_vpc_runtime,mesh_runtime runtime;
  class legend_prereq,certificate_map,github_protection,public_delegation,retained_revision,immutable_images prerequisite;
  class legend_deferred,deferred_security deferred;
```

## Evidence and boundaries

- Terraform owns the exact Cloud Run runtime identity, Shared VPC network/subnet self-links, and public/private managed-zone identifiers. GitOps renderers consume these values rather than reconstructing names.
- Config Connector is a single platform-GKE installation in namespaced mode. The bootstrap renderer derives every cell and environment-edge context from exact Terraform project/GSA outputs and GitOps destinations, rejects missing or ambiguous environment mappings, and applies the consolidated contexts centrally before seeding Argo. Workload clusters do not install Config Connector; actual admission and reconciliation remain unverified runtime behavior.
- Platform bootstrap uses the single exact `platform-bootstrap` WIF subject, pinned main/workflow claims, and the bootstrap-runner GSA. The protected environment and branch protection are external; token exchange and IAM enforcement were not exercised.
- The edge and cell manifests, Istio applications, workload ExternalDNS, VirtualServices, and Helm v2 Services render locally. Their CRD admission and runtime behavior remain authenticated-environment checks.
- The fail-closed edge path has two explicit phases. Operator input contains only a full certificate-map reference in the production edge project. Phase one selects one deterministic production owner with `edge-address-ready=false` and reconciles infrastructure only. After the exact `ComputeAddress/prod-products` becomes Ready, protected bootstrap reads `.status.address`, validates it as a deployable public IPv4 address, metadata-merges it into the same Argo cluster Secret, and sets `edge-address-ready=true`; only then can the DNS ApplicationSet render the `DNSEndpoint`. No operator-provided or fallback address is accepted, and no phase was cloud-executed locally.
- Terraform creates the public zone, but real parent-zone delegation remains external. The retained v3 revision must exist before the combined steady-state cohort is safe.
- The unauthenticated `allUsers` invoker is deliberate for this assignment. Request authentication and the other purple controls remain deferred.
