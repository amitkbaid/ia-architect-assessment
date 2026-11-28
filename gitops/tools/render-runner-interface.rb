#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "yaml"

abort "usage: render-runner-interface.rb PLATFORM_OUTPUT_JSON" unless ARGV.length == 1
raw = JSON.parse(File.read(ARGV.fetch(0)))
entry = raw.fetch("controller_workload_identities")
identities = entry.is_a?(Hash) && entry.key?("value") ? entry.fetch("value") : entry

document = {
  "apiVersion" => "v1", "kind" => "ConfigMap",
  "metadata" => {"name" => "terraform-runner-interface-values", "namespace" => "runner-system"},
  "data" => {
    "terraformBootstrapRunnerGsa" => identities.dig("terraform-bootstrap-runner", "service_account_email"),
    "packerRunnerGsa" => identities.dig("packer-runner", "service_account_email"),
    "ansibleNonprodRunnerGsa" => identities.dig("ansible-nonprod-runner", "service_account_email"),
    "ansibleProdRunnerGsa" => identities.dig("ansible-prod-runner", "service_account_email")
  }
}
abort "runner GSA output is incomplete" if document.fetch("data").values.any?(&:nil?)
puts YAML.dump(document).sub(/\A---\s*\n/, "")
