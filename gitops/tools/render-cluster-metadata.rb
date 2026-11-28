#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "yaml"

abort "usage: render-cluster-metadata.rb CELL_OUTPUT_JSON" unless ARGV.length == 1

unwrap = lambda do |raw, name|
  entry = raw.fetch(name)
  entry.is_a?(Hash) && entry.key?("value") ? entry.fetch("value") : entry
end
cell = JSON.parse(File.read(ARGV.fetch(0)))
registration = unwrap.call(cell, "cluster_registration")
cluster = unwrap.call(cell, "cluster_interface")
egress = unwrap.call(cell, "direct_vpc_egress")
zones = unwrap.call(cell, "dns_zones")
identity = unwrap.call(cell, "gitops_identity_interface")
external_dns_gsa = unwrap.call(cell, "external_dns_service_account_email")

abort "cluster IDs disagree" unless registration.fetch("name") == cluster.fetch("name")
abort "subnetwork outputs disagree" unless egress.fetch("subnetwork") == cluster.fetch("subnetwork")
pod_ranges = cluster.fetch("pod_range_names")
abort "exactly one pod range is required by the current annotation contract" unless pod_ranges.length == 1
abort "ExternalDNS outputs disagree" unless external_dns_gsa == identity.fetch("external_dns_service_account_email") && external_dns_gsa == cluster.fetch("external_dns_service_account_email")
abort "unexpected ExternalDNS KSA" unless identity.values_at("external_dns_ksa_namespace", "external_dns_ksa_name") == ["external-dns", "external-dns"]
private_suffix = zones.dig("private", "dns_name")
private_suffix = "#{private_suffix}." unless private_suffix.end_with?(".")
public_suffix = zones.dig("public", "dns_name")
public_suffix = "#{public_suffix}." unless public_suffix.end_with?(".")
gateway_fqdn = "mesh-gateway.#{registration.fetch('cell')}.#{registration.fetch('environment')}.#{private_suffix}"

document = {
  "apiVersion" => "v1",
  "kind" => "ConfigMap",
  "metadata" => {
    "name" => "cluster-ref-#{registration.fetch('cluster_id')}",
    "namespace" => "argocd",
    "labels" => {
      "platform.example.com/environment" => registration.fetch("environment"),
      "platform.example.com/ring" => registration.fetch("ring"),
      "platform.example.com/cell" => registration.fetch("cell"),
      "platform.example.com/cluster-id" => registration.fetch("cluster_id"),
      "platform.example.com/role" => "workload"
    },
    "annotations" => {
      "platform.example.com/project-id" => registration.fetch("project_id"),
      "platform.example.com/region" => registration.fetch("region"),
      "platform.example.com/karpenter-controller-gsa" => cluster.fetch("karpenter_controller_service_account_email"),
      "platform.example.com/karpenter-node-gsa" => cluster.fetch("karpenter_node_service_account_email"),
      "platform.example.com/network" => cluster.fetch("network"),
      "platform.example.com/subnetwork" => cluster.fetch("subnetwork"),
      "platform.example.com/pod-range" => pod_ranges.fetch(0),
      "platform.example.com/cloud-run-runtime-gsa" => identity.fetch("cloud_run_runtime_service_account_email"),
      "platform.example.com/external-dns-gsa" => external_dns_gsa,
      "platform.example.com/public-dns-project-id" => zones.dig("public", "project_id"),
      "platform.example.com/public-dns-zone" => zones.dig("public", "name"),
      "platform.example.com/public-dns-suffix" => public_suffix,
      "platform.example.com/private-dns-project-id" => zones.dig("private", "project_id"),
      "platform.example.com/private-dns-zone" => zones.dig("private", "name"),
      "platform.example.com/private-dns-suffix" => private_suffix,
      "platform.example.com/private-gateway-fqdn" => gateway_fqdn,
      "platform.example.com/config-connector-gsa" => identity.fetch("config_connector_service_account_email"),
      "platform.example.com/config-connector-ksa" => "#{identity.fetch('config_connector_ksa_namespace')}/#{identity.fetch('config_connector_ksa_name')}"
    }
  },
  "data" => {
    "name" => registration.fetch("cluster_id"),
    "project_id" => registration.fetch("project_id"),
    "region" => registration.fetch("region")
  }
}

puts YAML.dump(document).sub(/\A---\s*\n/, "")
