#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "set"
require "yaml"

abort "usage: render-kcc-contexts.rb CELL_OUTPUTS.json EDGE_APPLICATIONSET.yaml" unless ARGV.length == 2

cell_bundle = JSON.parse(File.read(ARGV.fetch(0)))
edge_appsets = YAML.load_stream(File.read(ARGV.fetch(1))).compact
abort "cell output bundle must be a non-empty object" unless cell_bundle.is_a?(Hash) && !cell_bundle.empty?

unwrap = lambda do |raw, name|
  entry = raw.fetch(name)
  entry.is_a?(Hash) && entry.key?("value") ? entry.fetch("value") : entry
end

records = cell_bundle.map do |bundle_key, raw|
  registration = unwrap.call(raw, "cluster_registration")
  identity = unwrap.call(raw, "gitops_identity_interface")
  abort "cell bundle key #{bundle_key} does not match cluster_id" unless bundle_key == registration.fetch("cluster_id")
  {
    "environment" => registration.fetch("environment"),
    "ring" => registration.fetch("ring"),
    "cell" => registration.fetch("cell"),
    "project_id" => registration.fetch("project_id"),
    "gsa" => identity.fetch("config_connector_service_account_email")
  }
end

context_sources = []
records.each do |record|
  ring = record.fetch("ring").sub(/^ring-/, "r")
  cell = record.fetch("cell").sub(/^cell-/, "c")
  abort "invalid ring/cell tuple" unless ring.match?(/^r\d+$/) && cell.match?(/^c\d+$/)
  context_sources << record.merge("namespace" => "kcc-#{record.fetch('environment')}-#{ring}-#{cell}")
end

edge_environments = edge_appsets.flat_map do |appset|
  destination_namespace = appset.dig("spec", "template", "spec", "destination", "namespace")
  if destination_namespace == "kcc-edge-{{.environment}}"
    elements = appset.dig("spec", "generators", 0, "list", "elements")
    abort "templated edge ApplicationSet must declare environments" unless elements.is_a?(Array) && !elements.empty?
    elements.map { |item| item.fetch("environment") }
  elsif destination_namespace&.match?(/^kcc-edge-(dev|stage|uat|prod)$/)
    [destination_namespace.delete_prefix("kcc-edge-")]
  else
    []
  end
end
abort "edge ApplicationSets must declare a non-empty environment list" if edge_environments.empty?
edge_environments = edge_environments.uniq

edge_environments.each do |environment|
  candidates = records.select { |record| record.fetch("environment") == environment }
  abort "no Terraform cell output supplies edge identity for #{environment}" if candidates.empty?
  projects = candidates.map { |record| record.fetch("project_id") }.uniq
  gsas = candidates.map { |record| record.fetch("gsa") }.uniq
  abort "ambiguous Terraform project for kcc-edge-#{environment}" unless projects.length == 1
  abort "ambiguous Config Connector GSA for kcc-edge-#{environment}" unless gsas.length == 1
  context_sources << {
    "namespace" => "kcc-edge-#{environment}",
    "project_id" => projects.fetch(0),
    "gsa" => gsas.fetch(0)
  }
end

duplicates = context_sources.group_by { |source| source.fetch("namespace") }.select { |_namespace, sources| sources.length != 1 }
abort "each KCC namespace must have exactly one context source: #{duplicates.keys.join(', ')}" unless duplicates.empty?

static_kcc_namespaces = Dir.glob(File.join(File.dirname(ARGV.fetch(1)), "..", "environments", "**", "kcc-appset.yaml")).map do |path|
  YAML.load_file(path).dig("spec", "template", "spec", "destination", "namespace")
end.compact
expected_namespaces = Set.new(static_kcc_namespaces + edge_environments.map { |environment| "kcc-edge-#{environment}" })
rendered_namespaces = Set.new(context_sources.map { |source| source.fetch("namespace") })
missing = expected_namespaces - rendered_namespaces
abort "KCC Application destinations lack bootstrap contexts: #{missing.to_a.sort.join(', ')}" unless missing.empty?

documents = context_sources.sort_by { |source| source.fetch("namespace") }.flat_map do |source|
  namespace = source.fetch("namespace")
  [
    {
      "apiVersion" => "v1", "kind" => "Namespace",
      "metadata" => {
        "name" => namespace,
        "annotations" => {"cnrm.cloud.google.com/project-id" => source.fetch("project_id")}
      }
    },
    {
      "apiVersion" => "core.cnrm.cloud.google.com/v1beta1", "kind" => "ConfigConnectorContext",
      "metadata" => {"name" => "configconnectorcontext.core.cnrm.cloud.google.com", "namespace" => namespace},
      "spec" => {"googleServiceAccount" => source.fetch("gsa")}
    }
  ]
end

puts documents.map { |document| YAML.dump(document) }.join
