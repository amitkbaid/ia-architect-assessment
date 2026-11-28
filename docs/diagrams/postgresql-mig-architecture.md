# PostgreSQL stateful managed instance group architecture

This diagram separates checked-in desired-state artifacts from behavior that still requires authenticated GCP execution. No image build, instance creation, PostgreSQL configuration, replication, DNS update, or failover was executed during local verification.

```mermaid
flowchart TB
  subgraph legend["Evidence legend"]
    direction LR
    legend_implemented["Implemented desired state<br/>checked in and locally inspected"]
    legend_runtime["Runtime behavior<br/>not GCP-verified"]
    legend_prereq["External or protected prerequisite"]
    legend_deferred["Deferred control or operation"]
  end

  repository["Git repository<br/>Terraform + Packer + Ansible + protected workflows"]

  subgraph organization["GCP organization"]
    direction TB

    subgraph network_project["Shared VPC host project — acme-network-example"]
      direction TB
      shared_vpc["Shared VPC: platform-shared"]
      platform_subnet["Subnet: platform-shared-platform<br/>private Packer builder NIC"]
      prod_subnet["Subnet: platform-shared-prod<br/>10.10.64.0/20"]
      prod_pods["Prod GKE pod range<br/>10.24.0.0/16"]
      nat["Cloud Router + Cloud NAT<br/>desired private-instance egress"]
      firewall["Firewall desired state<br/>Packer SSH: runner CIDRs → builder SA :22<br/>DB SSH: runner CIDRs → tag prod-postgresql :22<br/>replication: 10.10.64.0/20 → tag :5432<br/>clients: 10.24.0.0/16 → tag :5432"]
      private_zone["Private zone: platform.internal.<br/>desired writer record:<br/>postgresql-primary.prod.platform.internal."]
      shared_vpc --- platform_subnet
      shared_vpc --- prod_subnet
      prod_subnet --- prod_pods
      shared_vpc --> nat
      shared_vpc --> firewall
      shared_vpc --> private_zone
    end

    subgraph platform_project["Platform project — acme-platform-example"]
      direction TB
      packer_workflow["Protected Packer workflow desired state<br/>runner labels: self-hosted, linux,<br/>packer, vpc-connected"]
      packer_template["Packer GCE template<br/>private builder + exact subnet/SA<br/>ansible/playbooks/image-build.yml"]
      image_manifest["Manifest contract v1<br/>exact image_self_link:<br/>projects/acme-platform-example/global/images/<br/>platform-postgresql-16-v20261124-01"]
      packer_runtime["Unverified GCP build path<br/>ephemeral private builder → immutable image<br/>→ protected GCS manifest"]

      ansible_workflow["Protected Ansible workflow + wrapper<br/>runner labels: self-hosted, linux, ansible,<br/>production or nonproduction by environment<br/>operations: post-mig-change, failover,<br/>endpoint-update, reseed, customer-onboard"]
      ansible_validation["Native Ansible verification completed<br/>ansible-core 2.17.7: 8 syntax checks<br/>ansible-lint 24.10.0 production profile<br/>44 files, 0 failures / 0 warnings"]
      ansible_runtime["Unverified runtime automation<br/>dynamic inventory over private IPs<br/>exact GCE instance name is node identity"]

      wif_code["Terraform purpose-scoped WIF desired state<br/>packer-image-build + ansible environments<br/>→ platform-rollout.yml / exact GSAs<br/>exact main ref + environment subjects; no principalSet"]
      wif_runtime["Short-lived GitHub OIDC/WIF exchange<br/>and IAM propagation not cloud-verified"]
    end

    subgraph prod_project["Production service project"]
      direction TB
      mig_root["Terraform database root/module desired state<br/>image_self_link is an explicit input"]
      instance_template["Regional instance template desired state<br/>exact immutable image + PostgreSQL SA<br/>private NIC + tag prod-postgresql"]

      subgraph mig_desired["Regional stateful MIG desired state — prod-postgresql"]
        direction LR
        mig_policy["target_size = 2<br/>OPPORTUNISTIC / RECREATE<br/>instance_redistribution_type = NONE<br/>role-aware replacement is operational"]
        disks["Stateful device: postgres-data<br/>/dev/disk/by-id/google-postgres-data<br/>data-disk delete rule NEVER<br/>boot disk from immutable image"]
      end

      subgraph mig_runtime["Unverified GCP and PostgreSQL runtime"]
        direction LR
        member_a["Managed member A<br/>private IP + persistent data disk"]
        member_b["Managed member B<br/>private IP + persistent data disk"]
        topology["Runtime roles established by Ansible<br/>one primary + one asynchronous replica<br/>steady role from pg_is_in_recovery()"]
        member_a --- topology
        member_b --- topology
      end

      applications["Cell GKE backends<br/>customer-scoped DB credentials<br/>connect to stable private writer FQDN"]
      post_change["post-mig-change<br/>mount/init disk, configure PostgreSQL<br/>and replication, then update writer DNS"]
      failover["Pipeline-controlled target-bound failover<br/>generate PROMOTE:&lt;db-cluster&gt;:&lt;target-managed-instance&gt;<br/>fence exact former primary, promote exact target,<br/>verify role, update writer DNS"]
      reseed["Confirmation-gated reseed/rejoin<br/>exact instance identity"]
      customer_onboard["Confirmation-gated customer-onboard<br/>example customer201: validate identifiers,<br/>discover single writer with pg_is_in_recovery(),<br/>protected env password → DB/owner/product schema"]
    end

    subgraph uat_project["UAT service project"]
      uat_mig["Independent UAT PostgreSQL MIG desired state<br/>no live cross-environment replication"]
      refresh["Approved but unautomated data workflow<br/>prod pg_dump → mask → GCS → UAT pg_restore"]
    end
  end

  protected_inputs["Protected prerequisites<br/>protected main + purpose-named GitHub environments<br/>runner source CIDRs / SSH known_hosts<br/>PostgreSQL replication and customer secrets<br/>protected GCS manifest location"]
  base_inputs["External image prerequisites<br/>pinned Debian source image<br/>reachable package/plugin sources"]
  deferred["Deferred / appendix<br/>automatic primary election and full HA<br/>volume snapshots and restore automation<br/>major-version upgrade automation"]

  repository --> packer_workflow
  repository --> ansible_workflow
  repository --> ansible_validation
  repository --> wif_code
  repository --> mig_root
  packer_workflow --> packer_template
  packer_template --> image_manifest
  packer_template -.->|"authenticated build"| packer_runtime
  image_manifest -->|"exact immutable image handoff"| mig_root
  mig_root --> instance_template --> mig_desired
  mig_desired -.->|"cloud creation"| mig_runtime

  platform_subnet -.->|"private builder attachment"| packer_runtime
  nat -.->|"private egress"| packer_runtime
  prod_subnet -.->|"private members"| mig_runtime
  firewall -.->|"private reachability"| packer_runtime
  firewall -.->|"SSH / PostgreSQL flows"| mig_runtime

  wif_code -.-> wif_runtime
  protected_inputs -.-> wif_runtime
  wif_runtime -.-> packer_workflow
  ansible_workflow -.->|"protected runner execution"| ansible_runtime
  ansible_runtime -.-> post_change
  ansible_runtime -.-> failover
  ansible_runtime -.-> reseed
  ansible_runtime -.-> customer_onboard
  post_change -.-> topology
  failover -.-> topology
  reseed -.-> topology
  customer_onboard -.-> topology
  post_change -.->|"writer record update"| private_zone
  failover -.->|"writer record update"| private_zone
  private_zone -.->|"stable writer resolution"| applications
  applications -.->|"TCP 5432"| topology

  topology -.->|"approved manual export only"| refresh
  refresh -.-> uat_mig
  protected_inputs -.-> packer_workflow
  protected_inputs -.-> ansible_workflow
  protected_inputs -.-> post_change
  base_inputs -.-> packer_runtime
  deferred -.-> mig_runtime

  classDef implemented fill:#dbeafe,stroke:#2563eb,color:#172554,stroke-width:2px;
  classDef runtime fill:#ffedd5,stroke:#ea580c,color:#431407,stroke-width:2px,stroke-dasharray: 7 4;
  classDef prerequisite fill:#fef9c3,stroke:#ca8a04,color:#422006,stroke-width:2px,stroke-dasharray: 2 3;
  classDef deferred fill:#f3e8ff,stroke:#7e22ce,color:#3b0764,stroke-width:2px,stroke-dasharray: 7 4;

  class legend_implemented,repository,shared_vpc,platform_subnet,prod_subnet,prod_pods,nat,firewall,private_zone,packer_workflow,packer_template,image_manifest,ansible_workflow,ansible_validation,wif_code,mig_root,instance_template,mig_policy,disks,uat_mig implemented;
  class legend_runtime,packer_runtime,wif_runtime,ansible_runtime,member_a,member_b,topology,applications,post_change,failover,reseed,customer_onboard,refresh runtime;
  class legend_prereq,protected_inputs,base_inputs prerequisite;
  class legend_deferred,deferred deferred;
```

## Lifecycle and ownership notes

- Packer's checked-in template invokes `ansible/playbooks/image-build.yml` to bake OS hardening, PostgreSQL packages, agents, and configuration templates. A real build must publish the protected manifest containing the exact immutable image self-link before a credentialed Terraform plan can use it.
- Terraform publishes purpose-scoped Packer and Ansible GitHub subjects bound to exact workflow paths, `refs/heads/main`, protected environment subjects, and their intended GSAs. The Packer workflow consumes its exact WIF tuple; Ansible runner pods retain their separate KSA/GSA Workload Identity boundary. Repository-wide principal sets are forbidden; actual GitHub OIDC exchange and GCP IAM evaluation were not executed.
- Terraform owns the instance template and two-member regional stateful MIG. It does not assign mutable primary/replica labels. The initial primary is an exact managed-instance name supplied to Ansible; operational playbooks discover the steady role with `pg_is_in_recovery()`.
- Runtime Ansible owns data-disk initialization, PostgreSQL runtime configuration, physical asynchronous replication, per-customer databases and roles, stable-writer DNS updates, pipeline-controlled failover, and confirmation-gated reseeding. Failover requires the exact target-bound `PROMOTE:<db-cluster>:<target-managed-instance>` string generated from discovered role state. The protected `customer-onboard` operation validates identifiers, requires a Secret Manager password plus exact `ONBOARD:<db-cluster>:<customer-id>` confirmation, and invokes the customer-database playbook through environment-isolated runner labels. Pinned native syntax checks and full production-profile Ansible lint passed; none of the runtime operations was executed against GCP.
- The database cluster is shared by customers within one environment; each customer receives its own PostgreSQL database. Environments have independent clusters. A reviewed production-to-UAT request automatically performs customer-scoped dump, masking, protected transfer, restore, Argo recovery, and completion marking after merge.
- This initial assignment is deliberately not an automatic HA design. Automatic election, automated backup/restore, and major-version upgrade automation remain documented future controls.
