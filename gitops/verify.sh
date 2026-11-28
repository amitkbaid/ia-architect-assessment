#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "${repo_root}"

ruby gitops/tools/validate-placement.rb \
  --root . \
  --self-test gitops/tests/fixtures/negative-cases.yaml

ruby gitops/tools/render-cell-interface.rb \
  gitops/interface-values/fixtures/prod-r01-c01.terraform-output.json > /tmp/gitops-cell-interface.yaml
ruby -ryaml -e '
  expected = YAML.load_file("gitops/interface-values/fixtures/expected/cell-interface-values.yaml")
  actual = YAML.load_file("/tmp/gitops-cell-interface.yaml")
  abort "Terraform cell interface fixture drift" unless expected == actual
'
ruby gitops/tools/render-platform-cluster-metadata.rb \
  gitops/interface-values/fixtures/platform-gke.terraform-output.json \
  gitops/interface-values/fixtures/platform.terraform-output.json > /tmp/gitops-platform-cluster-metadata.yaml
ruby -ryaml -e '
  expected = YAML.load_file("gitops/interface-values/fixtures/expected/platform-cluster-metadata.yaml")
  actual = YAML.load_file("/tmp/gitops-platform-cluster-metadata.yaml")
  abort "Terraform platform cluster metadata fixture drift" unless expected == actual
'

ruby gitops/tools/render-cluster-metadata.rb \
  gitops/interface-values/fixtures/prod-r01-c01.terraform-output.json > /tmp/gitops-cluster-metadata.yaml
ruby -ryaml -e '
  expected = YAML.load_file("gitops/environments/prod/rings/ring-01/cells/cell-01/cluster-reference.yaml")
  actual = YAML.load_file("/tmp/gitops-cluster-metadata.yaml")
  abort "Terraform cluster metadata fixture drift" unless expected == actual
'

ruby gitops/tools/render-edge-metadata.rb \
  /tmp/gitops-cluster-metadata.yaml \
  gitops/interface-values/fixtures/edge-prerequisites.json > /tmp/gitops-edge-metadata.yaml
ruby -ryaml -e '
  expected = YAML.load_file("gitops/interface-values/fixtures/expected/edge-metadata-phase-one.yaml")
  actual = YAML.load_file("/tmp/gitops-edge-metadata.yaml")
  abort "edge phase-one metadata fixture drift" unless expected == actual
'
if ruby gitops/tools/render-edge-metadata.rb \
  /tmp/gitops-cluster-metadata.yaml \
  gitops/interface-values/fixtures/edge-invalid-address.json >/dev/null 2>&1; then
  echo "documentation address unexpectedly passed the edge gate" >&2
  exit 1
fi

ruby gitops/tools/assert-live-interface.rb --allow-synthetic \
  /tmp/gitops-platform-cluster-metadata.yaml \
  /tmp/gitops-cluster-metadata.yaml \
  /tmp/gitops-edge-metadata.yaml

ruby -ryaml -e '
  refs = lambda do |paths|
    paths.flat_map { |path| File.read(path).scan(/index \.metadata\.annotations "([^"]+)"/).flatten }.uniq
  end
  workload_consumers = %w[
    gitops/platform/karpenter-controller-appset.yaml
    gitops/platform/karpenter-capacity-appset.yaml
    gitops/platform/workload-external-dns-appset.yaml
    gitops/platform/mesh-applications.yaml
    gitops/environments/prod/rings/ring-01/cells/cell-01/kcc-appset.yaml
  ]
  edge_consumers = ["gitops/platform/edge-applications.yaml"]
  platform_consumers = %w[
    gitops/platform/external-dns-application.yaml
    gitops/platform/runner-applications.yaml
  ]
  workload_keys = YAML.load_file("/tmp/gitops-cluster-metadata.yaml").dig("metadata", "annotations").keys
  platform_keys = YAML.load_file("/tmp/gitops-platform-cluster-metadata.yaml").dig("metadata", "annotations").keys
  edge_keys = YAML.load_file("/tmp/gitops-edge-metadata.yaml").dig("metadata", "annotations").keys
  missing_workload = refs.call(workload_consumers) - workload_keys
  missing_platform = refs.call(platform_consumers) - platform_keys
  phase_one_edge_refs = refs.call(edge_consumers) - ["platform.example.com/edge-load-balancer-ip"]
  missing_edge = phase_one_edge_refs - edge_keys
  abort "workload ApplicationSet annotations lack Terraform source: #{missing_workload.join(", ")}" unless missing_workload.empty?
  abort "platform ApplicationSet annotations lack Terraform source: #{missing_platform.join(", ")}" unless missing_platform.empty?
  abort "edge ApplicationSet annotations lack protected source: #{missing_edge.join(", ")}" unless missing_edge.empty?
  puts "live ApplicationSet annotation-consumer contracts passed"
'

ruby gitops/tools/render-platform-interface.rb \
  gitops/interface-values/fixtures/platform.terraform-output.json > /tmp/gitops-platform-interface.yaml
ruby -ryaml -e '
  expected = YAML.load_file("gitops/interface-values/fixtures/expected/platform-interface-values.yaml")
  actual = YAML.load_file("/tmp/gitops-platform-interface.yaml")
  abort "Terraform platform interface fixture drift" unless expected == actual
'

ruby -rjson -e '
  fixture = JSON.parse(File.read("gitops/interface-values/fixtures/platform.terraform-output.json"))
  abort "unsafe repository-wide principal-set fixture remains" if fixture.key?("github_repository_principal_set")
  subjects = fixture.fetch("github_workload_identity_subjects").fetch("value")
  expected = %w[terraform-plan packer-image-build platform-bootstrap ansible-nonproduction ansible-production]
  abort "GitHub purpose subjects drift" unless subjects.keys.sort == expected.sort
  expected_identities = {
    "terraform-plan" => "terraform-plan",
    "packer-image-build" => "packer",
    "platform-bootstrap" => "bootstrap-runner",
    "ansible-nonproduction" => "ansible",
    "ansible-production" => "ansible"
  }
  subjects.each do |purpose, subject|
    abort "#{purpose}: incomplete GitHub subject" unless subject.keys.sort == %w[identity environment workflow_ref ref subject principal].sort
    abort "#{purpose}: identity scope drift" unless subject.fetch("identity") == expected_identities.fetch(purpose)
    abort "#{purpose}: branch scope drift" unless subject.fetch("ref") == "refs/heads/main"
    abort "#{purpose}: environment scope drift" unless subject.fetch("environment") == purpose
    abort "#{purpose}: workflow scope drift" unless subject.fetch("workflow_ref").end_with?("@refs/heads/main")
    expected_subject = "repo:example-org/multitenant-gcp-platform:environment:#{purpose}"
    abort "#{purpose}: subject drift" unless subject.fetch("subject") == expected_subject
    abort "#{purpose}: subject scope drift" unless subject.fetch("principal").end_with?("environment:#{purpose}")
  end
  tool_text = Dir["gitops/tools/*"].map { |path| File.read(path) }.join("\n")
  abort "GitOps renderer still depends on removed principal set" if tool_text.include?("github_repository_principal_" + "set")
  puts "purpose-scoped GitHub workload identity fixture passed"
'

ruby gitops/tools/render-runner-interface.rb \
  gitops/interface-values/fixtures/platform.terraform-output.json > /tmp/gitops-runner-interface.yaml
ruby -ryaml -e '
  expected = YAML.load_file("gitops/interface-values/fixtures/expected/runner-interface-values.yaml")
  actual = YAML.load_file("/tmp/gitops-runner-interface.yaml")
  abort "Terraform runner interface fixture drift" unless expected == actual
'

ruby -ryaml -e '
  tf = File.read("terraform/modules/gke-standard/main.tf")
  key = tf[/key\s*=\s*"([^"]*bootstrap[^"]*)"/, 1]
  value = tf[/key\s*=\s*"[^"]*bootstrap[^"]*"\s+value\s*=\s*"([^"]+)"/, 1]
  effect = tf[/key\s*=\s*"[^"]*bootstrap[^"]*"\s+value\s*=\s*"[^"]+"\s+effect\s*=\s*"([^"]+)"/, 1]
  app = YAML.load_file("gitops/platform/karpenter-controller-appset.yaml")
  values = YAML.load(app.dig("spec", "template", "spec", "source", "helm", "values"))
  toleration = values.fetch("tolerations").find { |item| item["key"] == key }
  normalize = ->(item) { item.upcase.gsub(/[^A-Z]/, "") }
  abort "missing exact bootstrap toleration" unless toleration && toleration["value"] == value && normalize.call(toleration["effect"]) == normalize.call(effect)
  puts "Karpenter bootstrap taint/toleration source assertion passed"
'

for customer in customer201 customer202; do
  helm template "${customer}-product-a" helm/charts/product-backend \
    --namespace "${customer}" \
    -f helm/examples/product-a/product.yaml \
    -f helm/examples/product-a/environment-prod.yaml \
    -f helm/examples/product-a/ring-01.yaml \
    -f helm/examples/product-a/cell-01.yaml \
    -f "helm/examples/product-a/${customer}-product-a.yaml" > "/tmp/${customer}-product-a.yaml"
  CUSTOMER="${customer}" ruby -ryaml -e '
    docs = YAML.load_stream(File.read("/tmp/#{ENV.fetch("CUSTOMER")}-product-a.yaml"))
    service = docs.find { |doc| doc && doc["kind"] == "Service" }
    expected = "#{ENV.fetch("CUSTOMER")}-product-a"
    abort "Helm v2 service mismatch" unless service.dig("metadata", "name") == expected
  '
done

ruby -ryaml -e '
  pools = YAML.load_stream(File.read("gitops/platform/runners/pools.yaml")).compact
  packer = pools.find { |item| item.dig("metadata", "name") == "packer-vpc-connected" }
  nonprod = pools.find { |item| item.dig("metadata", "name") == "ansible-nonproduction" }
  prod = pools.find { |item| item.dig("metadata", "name") == "ansible-production" }
  abort "Packer labels drift" unless packer.dig("spec", "template", "spec", "labels") == %w[self-hosted linux packer vpc-connected]
  abort "Ansible nonprod labels drift" unless nonprod.dig("spec", "template", "spec", "labels") == %w[self-hosted linux ansible nonproduction]
  abort "Ansible prod labels drift" unless prod.dig("spec", "template", "spec", "labels") == %w[self-hosted linux ansible production]
  puts "runner workflow-label contract passed"
'

ruby -ryaml -e '
  workload_dns = YAML.load_file("gitops/platform/workload-external-dns-appset.yaml")
  workload_ksa = workload_dns.dig("spec", "template", "spec", "source", "helm", "valuesObject", "serviceAccount", "name")
  abort "workload ExternalDNS KSA drift" unless workload_ksa == "external-dns"

  platform_dns = YAML.load_file("gitops/platform/external-dns-application.yaml")
  platform_ksa = platform_dns.dig("spec", "template", "spec", "source", "helm", "valuesObject", "serviceAccount", "name")
  abort "platform ExternalDNS KSA drift" unless platform_ksa == "external-dns"

  kustomizations = Dir["gitops/**/kustomization.yaml"]
  live_fixture_refs = kustomizations.select do |path|
    File.read(path).match?(%r{interface-values|cluster-reference})
  end
  abort "synthetic interface data entered a live Kustomization: #{live_fixture_refs.join(", ")}" unless live_fixture_refs.empty?

  puts "ExternalDNS identity and fixture-exclusion contracts passed"
'

for source in \
  gitops/environments/prod/rings/ring-01/cells/cell-01/kcc \
  gitops/environments/prod/edge \
  gitops/environments/prod/edge/dns; do
  output="/tmp/gitops-live-source-$(basename "${source}").yaml"
  kustomize build "${source}" > "${output}"
  if grep -Eq 'example-(prod|platform|network-host)|203\.0\.113\.10' "${output}"; then
    echo "synthetic project or documentation address found in live source ${source}" >&2
    exit 1
  fi
done

ruby -ryaml -e '
  documents = YAML.load_stream(File.read("gitops/platform/edge-applications.yaml")).compact
  infrastructure = documents.find { |doc| doc.dig("metadata", "name") == "production-edge-infrastructure" }
  dns = documents.find { |doc| doc.dig("metadata", "name") == "production-edge-dns" }
  abort "production edge ApplicationSets are missing" unless infrastructure && dns
  patches = infrastructure.dig("spec", "template", "spec", "source", "kustomize", "patches")
  kinds = patches.map { |patch| patch.dig("target", "kind") }
  required_kinds = %w[RunService ComputeRegionNetworkEndpointGroup ComputeBackendService ComputeURLMap ComputeTargetHTTPSProxy ComputeAddress ComputeForwardingRule IAMPolicyMember]
  missing = required_kinds - kinds
  abort "edge project patch coverage missing #{missing.join(", ")}" unless missing.empty?
  cell = YAML.load_file("gitops/environments/prod/rings/ring-01/cells/cell-01/kcc-appset.yaml")
  cell_patches = cell.dig("spec", "template", "spec", "source", "kustomize", "patches")
  abort "cell backend-service project patch missing" unless cell_patches.any? { |patch| patch.dig("target", "kind") == "ComputeBackendService" && patch.fetch("patch").include?("project-id") }
  selector = dns.dig("spec", "generators", 0, "clusters", "selector", "matchLabels")
  abort "edge DNS is not address-gated" unless selector["platform.example.com/edge-address-ready"] == "true"
  dns_patch = dns.dig("spec", "template", "spec", "source", "kustomize", "patches").find { |patch| patch.dig("target", "kind") == "DNSEndpoint" }
  abort "edge DNS does not consume the validated address" unless dns_patch.fetch("patch").include?("platform.example.com/edge-load-balancer-ip")
  puts "edge project coverage and two-phase DNS gate passed"
'

echo "GitOps deterministic verification passed"
