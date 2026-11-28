#!/usr/bin/env ruby
# frozen_string_literal: true

require "optparse"
require "yaml"

allow_synthetic = false
OptionParser.new { |parser| parser.on("--allow-synthetic") { allow_synthetic = true } }.parse!
abort "usage: assert-live-interface.rb [--allow-synthetic] METADATA_YAML..." if ARGV.empty?

common = %w[
  platform.example.com/project-id
  platform.example.com/region
  platform.example.com/karpenter-controller-gsa
  platform.example.com/karpenter-node-gsa
  platform.example.com/network
  platform.example.com/subnetwork
  platform.example.com/pod-range
  platform.example.com/external-dns-gsa
]
workload = %w[
  platform.example.com/cloud-run-runtime-gsa
  platform.example.com/public-dns-project-id
  platform.example.com/public-dns-zone
  platform.example.com/public-dns-suffix
  platform.example.com/private-dns-project-id
  platform.example.com/private-dns-zone
  platform.example.com/private-dns-suffix
  platform.example.com/private-gateway-fqdn
  platform.example.com/config-connector-gsa
  platform.example.com/config-connector-ksa
]
platform = %w[
  platform.example.com/public-dns-project-id
  platform.example.com/public-dns-zone
  platform.example.com/public-dns-suffix
  platform.example.com/config-connector-gsa
  platform.example.com/terraform-bootstrap-runner-gsa
  platform.example.com/packer-runner-gsa
  platform.example.com/ansible-nonprod-runner-gsa
  platform.example.com/ansible-prod-runner-gsa
]

ARGV.each do |path|
  document = YAML.load_file(path)
  labels = document.dig("metadata", "labels") || {}
  annotations = document.dig("metadata", "annotations") || {}
  role = labels["platform.example.com/role"]
  abort "#{path}: role must be workload or platform" unless %w[workload platform].include?(role)
  required = common + (role == "workload" ? workload : platform)
  missing = required.reject { |key| annotations[key].is_a?(String) && !annotations[key].empty? }
  abort "#{path}: missing annotations #{missing.join(', ')}" unless missing.empty?
  if labels["platform.example.com/edge-owner"] == "true"
    edge_required = %w[
      platform.example.com/edge-certificate-map-ref
      platform.example.com/edge-product-a-wildcard
    ]
    edge_missing = edge_required.reject { |key| annotations[key].is_a?(String) && !annotations[key].empty? }
    abort "#{path}: missing edge annotations #{edge_missing.join(', ')}" unless edge_missing.empty?
    ready = labels["platform.example.com/edge-address-ready"]
    abort "#{path}: edge address readiness must be true or false" unless %w[true false].include?(ready)
    if ready == "true"
      address = annotations["platform.example.com/edge-load-balancer-ip"]
      abort "#{path}: ready edge lacks a load balancer address" unless address.is_a?(String) && !address.empty?
    end
  end
  %w[platform.example.com/network platform.example.com/subnetwork].each do |key|
    abort "#{path}: #{key} is not a full self-link" unless annotations.fetch(key).start_with?("https://www.googleapis.com/compute/")
  end
  unless allow_synthetic
    flattened = (labels.values + annotations.values).join("\n")
    abort "#{path}: synthetic interface values are not deployable" if flattened.match?(/example-(?:prod|platform|network-host)|\.example\.com/)
  end
end

puts "live Argo cluster-interface metadata gate passed for #{ARGV.length} object(s)"
