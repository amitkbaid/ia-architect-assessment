#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "open3"
require "tempfile"
require "yaml"

root = File.expand_path("../..", __dir__)
fixture = JSON.parse(File.read(File.join(root, "gitops/interface-values/fixtures/prod-r01-c01.terraform-output.json")))
bundle = {}

%w[dev stage uat prod].each do |environment|
  cell = Marshal.load(Marshal.dump(fixture))
  registration = cell.fetch("cluster_registration").fetch("value")
  registration["environment"] = environment
  registration["ring"] = "ring-01"
  registration["cell"] = "cell-01"
  registration["cluster_id"] = "#{environment}-r01-c01-gke-01"
  registration["name"] = "#{environment}-cell-01"
  registration["project_id"] = "synthetic-#{environment}"
  identity = cell.fetch("gitops_identity_interface").fetch("value")
  identity["config_connector_service_account_email"] = "config-connector@synthetic-platform.iam.gserviceaccount.com"
  bundle[registration.fetch("cluster_id")] = cell
end

Tempfile.create(["kcc-context-bundle", ".json"]) do |file|
  file.write(JSON.generate(bundle))
  file.flush
  command = [
    "ruby", File.join(root, "scripts/pipeline/render-kcc-contexts.rb"), file.path,
    File.join(root, "gitops/platform/edge-applications.yaml")
  ]
  output, error, status = Open3.capture3(*command)
  abort error unless status.success?
  documents = YAML.load_stream(output).compact
  contexts = documents.select { |document| document["kind"] == "ConfigConnectorContext" }
  namespaces = contexts.map { |document| document.dig("metadata", "namespace") }
  expected_edges = %w[dev stage uat prod].map { |environment| "kcc-edge-#{environment}" }
  abort "edge context coverage mismatch" unless (expected_edges - namespaces).empty?
  abort "duplicate context source rendered" unless namespaces.uniq.length == namespaces.length
  abort "expected four cell and four edge contexts" unless contexts.length == 8

  conflicting = Marshal.load(Marshal.dump(bundle.fetch("prod-r01-c01-gke-01")))
  conflicting.fetch("cluster_registration").fetch("value")["cluster_id"] = "prod-r01-c02-gke-01"
  conflicting.fetch("cluster_registration").fetch("value")["cell"] = "cell-02"
  conflicting.fetch("gitops_identity_interface").fetch("value")["config_connector_service_account_email"] = "wrong@synthetic-platform.iam.gserviceaccount.com"
  bundle["prod-r01-c02-gke-01"] = conflicting
  file.rewind
  file.truncate(0)
  file.write(JSON.generate(bundle))
  file.flush
  _bad_output, _bad_error, bad_status = Open3.capture3(*command)
  abort "ambiguous environment GSA was accepted" if bad_status.success?
end

puts "Central KCC cell/edge context coverage and ambiguity checks passed."
