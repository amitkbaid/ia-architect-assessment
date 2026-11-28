#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "yaml"

abort "usage: render-cell-interface.rb TERRAFORM_OUTPUT_JSON" unless ARGV.length == 1

raw = JSON.parse(File.read(ARGV.fetch(0)))
value = lambda do |name|
  entry = raw.fetch(name)
  entry.is_a?(Hash) && entry.key?("value") ? entry.fetch("value") : entry
end

registration = value.call("cluster_registration")
egress = value.call("direct_vpc_egress")
runtime_sa = value.call("cloud_run_runtime_service_account_email")
identity = value.call("gitops_identity_interface")
zones = value.call("dns_zones")

abort "runtime service-account outputs disagree" unless runtime_sa == identity.fetch("cloud_run_runtime_service_account_email")
abort "cell and egress regions disagree" unless registration.fetch("region") == egress.fetch("region")
abort "private DNS zone must be private" unless zones.dig("private", "visibility") == "private"
abort "public DNS zone must be public" unless zones.dig("public", "visibility") == "public"
abort "network must be a full self-link" unless egress.fetch("network").start_with?("https://www.googleapis.com/compute/")
abort "subnetwork must be a full self-link" unless egress.fetch("subnetwork").start_with?("https://www.googleapis.com/compute/")

private_suffix = zones.dig("private", "dns_name")
private_suffix = "#{private_suffix}." unless private_suffix.end_with?(".")
gateway_fqdn = "mesh-gateway.#{registration.fetch('cell')}.#{registration.fetch('environment')}.#{private_suffix}"
gateway_base_url = "http://#{gateway_fqdn}/product-a/api"

document = {
  "apiVersion" => "v1",
  "kind" => "ConfigMap",
  "metadata" => {"name" => "terraform-interface-values", "namespace" => "argocd"},
  "data" => {
    "clusterId" => registration.fetch("cluster_id"),
    "projectId" => registration.fetch("project_id"),
    "region" => registration.fetch("region"),
    "networkProjectId" => egress.fetch("network_project_id"),
    "networkSelfLink" => egress.fetch("network"),
    "subnetworkSelfLink" => egress.fetch("subnetwork"),
    "cloudRunRuntimeServiceAccountEmail" => runtime_sa,
    "configConnectorServiceAccountEmail" => identity.fetch("config_connector_service_account_email"),
    "configConnectorKsaNamespace" => identity.fetch("config_connector_ksa_namespace"),
    "configConnectorKsaName" => identity.fetch("config_connector_ksa_name"),
    "publicDnsProjectId" => zones.dig("public", "project_id"),
    "publicDnsZoneName" => zones.dig("public", "name"),
    "publicDnsSuffix" => zones.dig("public", "dns_name"),
    "privateDnsProjectId" => zones.dig("private", "project_id"),
    "privateDnsZoneName" => zones.dig("private", "name"),
    "privateDnsSuffix" => private_suffix,
    "privateDnsNetwork" => zones.dig("private", "network"),
    "privateGatewayFqdn" => gateway_fqdn,
    "privateGatewayBaseUrl" => gateway_base_url
  }
}

puts YAML.dump(document).sub(/\A---\s*\n/, "")
