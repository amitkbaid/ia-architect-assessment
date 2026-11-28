#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "open3"
require "pathname"
require "tmpdir"
require "yaml"

root = Pathname.new(__dir__).join("../..").realpath
renderer = root.join("gitops/tools/render-edge-metadata.rb")
cluster_renderer = root.join("gitops/tools/render-cluster-metadata.rb")
input_validator = root.join("scripts/pipeline/validate-edge-input.rb")
cluster_fixture = root.join("gitops/interface-values/fixtures/prod-r01-c01.terraform-output.json")
phase_one_fixture = root.join("gitops/interface-values/fixtures/edge-prerequisites.json")
invalid_address_fixture = root.join("gitops/interface-values/fixtures/edge-invalid-address.json")

def run_success(*command)
  stdout, stderr, status = Open3.capture3(*command.map(&:to_s))
  abort "command failed: #{command.join(" ")}\n#{stderr}" unless status.success?
  stdout
end

def require_failure(*command)
  _stdout, _stderr, status = Open3.capture3(*command.map(&:to_s))
  abort "expected command to fail: #{command.join(" ")}" if status.success?
end

Dir.mktmpdir("edge-bootstrap-validation") do |directory|
  temp = Pathname.new(directory)
  cluster_metadata = temp.join("cluster.yaml")
  cluster_metadata.write(run_success("ruby", cluster_renderer, cluster_fixture))

  run_success("ruby", input_validator, "phase-one", phase_one_fixture)
  phase_one = YAML.safe_load(run_success("ruby", renderer, cluster_metadata, phase_one_fixture))
  labels = phase_one.fetch("metadata").fetch("labels")
  annotations = phase_one.fetch("metadata").fetch("annotations")
  abort "phase one did not select the edge owner" unless labels.fetch("platform.example.com/edge-owner") == "true"
  abort "phase one exposed DNS before address readiness" unless labels.fetch("platform.example.com/edge-address-ready") == "false"
  abort "phase one unexpectedly contains an address" if annotations.key?("platform.example.com/edge-load-balancer-ip")

  phase_two_input = temp.join("phase-two.json")
  phase_two_input.write(JSON.pretty_generate(JSON.parse(phase_one_fixture.read).merge("load_balancer_ip" => "8.8.8.8")))
  phase_two = YAML.safe_load(run_success("ruby", renderer, cluster_metadata, phase_two_input))
  phase_two_labels = phase_two.fetch("metadata").fetch("labels")
  phase_two_annotations = phase_two.fetch("metadata").fetch("annotations")
  abort "phase two did not enable DNS" unless phase_two_labels.fetch("platform.example.com/edge-address-ready") == "true"
  abort "phase two did not preserve the status-derived address" unless phase_two_annotations.fetch("platform.example.com/edge-load-balancer-ip") == "8.8.8.8"

  require_failure("ruby", input_validator, "phase-one", phase_two_input)
  require_failure("ruby", renderer, cluster_metadata, invalid_address_fixture)

  private_address = temp.join("private-address.json")
  private_address.write(JSON.pretty_generate(JSON.parse(phase_one_fixture.read).merge("load_balancer_ip" => "10.1.2.3")))
  require_failure("ruby", renderer, cluster_metadata, private_address)

  wrong_project = temp.join("wrong-project.json")
  wrong_project.write(JSON.pretty_generate("certificate_map_ref" => "projects/another-project/locations/global/certificateMaps/prod-products"))
  require_failure("ruby", renderer, cluster_metadata, wrong_project)
end

puts "Validated fail-closed two-phase edge bootstrap allow and deny cases."
