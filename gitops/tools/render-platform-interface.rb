#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "yaml"

abort "usage: render-platform-interface.rb PLATFORM_OUTPUT_JSON" unless ARGV.length == 1
raw = JSON.parse(File.read(ARGV.fetch(0)))
value = lambda do |name|
  entry = raw.fetch(name)
  entry.is_a?(Hash) && entry.key?("value") ? entry.fetch("value") : entry
end

identities = value.call("controller_workload_identities")
zones = value.call("dns_zones")
packer_network = value.call("packer_network_interface")
expected_subjects = {
  "external-dns" => ["external-dns", "external-dns"],
  "terraform-bootstrap-runner" => ["runner-terraform", "terraform-bootstrap-runner"],
  "packer-runner" => ["runner-packer", "packer-runner"],
  "ansible-nonprod-runner" => ["runner-ansible-nonprod", "ansible-runner"],
  "ansible-prod-runner" => ["runner-ansible-prod", "ansible-runner"]
}
expected_subjects.each do |key, expected|
  actual = identities.fetch(key).values_at("kubernetes_namespace", "kubernetes_name")
  abort "#{key} KSA subject mismatch" unless actual == expected
end
abort "Ansible pools must share one GSA" unless identities.dig("ansible-nonprod-runner", "service_account_email") == identities.dig("ansible-prod-runner", "service_account_email")
abort "Packer identity/network handoff mismatch" unless packer_network.fetch("builder_service_account_email") == identities.dig("packer-runner", "service_account_email")

document = {
  "apiVersion" => "v1",
  "kind" => "ConfigMap",
  "metadata" => {"name" => "terraform-platform-interface-values", "namespace" => "argocd"},
  "data" => {
    "externalDnsGsa" => identities.dig("external-dns", "service_account_email"),
    "terraformBootstrapRunnerGsa" => identities.dig("terraform-bootstrap-runner", "service_account_email"),
    "packerRunnerGsa" => identities.dig("packer-runner", "service_account_email"),
    "ansibleNonprodRunnerGsa" => identities.dig("ansible-nonprod-runner", "service_account_email"),
    "ansibleProdRunnerGsa" => identities.dig("ansible-prod-runner", "service_account_email"),
    "publicDnsProjectId" => zones.dig("public", "project_id"),
    "publicDnsZoneName" => zones.dig("public", "name"),
    "publicDnsSuffix" => zones.dig("public", "dns_name"),
    "privateDnsProjectId" => zones.dig("private", "project_id"),
    "privateDnsZoneName" => zones.dig("private", "name"),
    "privateDnsSuffix" => zones.dig("private", "dns_name"),
    "packerSubnetworkSelfLink" => packer_network.fetch("subnetwork_self_link")
  }
}

puts YAML.dump(document).sub(/\A---\s*\n/, "")
