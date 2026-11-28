#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "yaml"

abort "usage: render-platform-cluster-metadata.rb PLATFORM_GKE_OUTPUT_JSON PLATFORM_FOUNDATION_OUTPUT_JSON" unless ARGV.length == 2
unwrap = lambda do |raw, name|
  entry = raw.fetch(name)
  entry.is_a?(Hash) && entry.key?("value") ? entry.fetch("value") : entry
end
gke = JSON.parse(File.read(ARGV.fetch(0)))
foundation = JSON.parse(File.read(ARGV.fetch(1)))
registration = unwrap.call(gke, "cluster_registration")
cluster = unwrap.call(gke, "cluster_interface")
identities = unwrap.call(foundation, "controller_workload_identities")
zones = unwrap.call(foundation, "dns_zones")
abort "platform cluster names disagree" unless registration.fetch("name") == cluster.fetch("name")
pod_ranges = cluster.fetch("pod_range_names")
abort "exactly one platform pod range is required" unless pod_ranges.length == 1

required = %w[config-connector external-dns terraform-bootstrap-runner packer-runner ansible-nonprod-runner ansible-prod-runner]
abort "platform identity records are incomplete" unless required.all? { |key| identities.key?(key) }
abort "Ansible runner GSAs disagree" unless identities.dig("ansible-nonprod-runner", "service_account_email") == identities.dig("ansible-prod-runner", "service_account_email")

document = {
  "apiVersion" => "v1", "kind" => "ConfigMap",
  "metadata" => {
    "name" => "cluster-ref-platform-gke", "namespace" => "argocd",
    "labels" => {
      "platform.example.com/environment" => "platform",
      "platform.example.com/ring" => "platform",
      "platform.example.com/cell" => "platform",
      "platform.example.com/cluster-id" => registration.fetch("name"),
      "platform.example.com/role" => "platform"
    },
    "annotations" => {
      "platform.example.com/project-id" => registration.fetch("project_id"),
      "platform.example.com/region" => registration.fetch("region"),
      "platform.example.com/karpenter-controller-gsa" => cluster.fetch("karpenter_controller_service_account_email"),
      "platform.example.com/karpenter-node-gsa" => cluster.fetch("karpenter_node_service_account_email"),
      "platform.example.com/network" => cluster.fetch("network"),
      "platform.example.com/subnetwork" => cluster.fetch("subnetwork"),
      "platform.example.com/pod-range" => pod_ranges.fetch(0),
      "platform.example.com/external-dns-gsa" => identities.dig("external-dns", "service_account_email"),
      "platform.example.com/public-dns-project-id" => zones.dig("public", "project_id"),
      "platform.example.com/public-dns-zone" => zones.dig("public", "name"),
      "platform.example.com/public-dns-suffix" => zones.dig("public", "dns_name"),
      "platform.example.com/private-dns-project-id" => zones.dig("private", "project_id"),
      "platform.example.com/private-dns-zone" => zones.dig("private", "name"),
      "platform.example.com/private-dns-suffix" => zones.dig("private", "dns_name"),
      "platform.example.com/config-connector-gsa" => identities.dig("config-connector", "service_account_email"),
      "platform.example.com/terraform-bootstrap-runner-gsa" => identities.dig("terraform-bootstrap-runner", "service_account_email"),
      "platform.example.com/packer-runner-gsa" => identities.dig("packer-runner", "service_account_email"),
      "platform.example.com/ansible-nonprod-runner-gsa" => identities.dig("ansible-nonprod-runner", "service_account_email"),
      "platform.example.com/ansible-prod-runner-gsa" => identities.dig("ansible-prod-runner", "service_account_email")
    }
  },
  "data" => {"name" => registration.fetch("name"), "project_id" => registration.fetch("project_id"), "region" => registration.fetch("region")}
}
puts YAML.dump(document).sub(/\A---\s*\n/, "")
