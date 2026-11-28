#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"

root = File.expand_path("..", __dir__)
main = File.read(File.join(root, "main.tf"), encoding: "UTF-8")
outputs = File.read(File.join(root, "outputs.tf"), encoding: "UTF-8")
fixtures = JSON.parse(File.read(File.join(__dir__, "fixtures", "github-oidc-claims.json"), encoding: "UTF-8"))
repository = "acme/platform"

main_tuples = {
  "terraform-apply" => ["terraform-apply", "terraform-apply", "platform-rollout.yml"],
  "packer" => ["packer", "packer-image-build", "platform-rollout.yml"],
  "bootstrap-runner" => ["bootstrap-runner", "platform-bootstrap", "platform-rollout.yml"],
  "ansible-nonproduction" => ["ansible", "ansible-nonproduction", "platform-rollout.yml"],
  "ansible-production" => ["ansible", "ansible-production", "platform-rollout.yml"]
}.freeze

allows = lambda do |claim|
  next false unless claim["repository"] == repository
  if claim["requested_identity"] == "terraform-plan"
    claim["ref"]&.match?(%r{\Arefs/pull/[0-9]+/merge\z}) &&
      claim["base_ref"] == "main" &&
      claim["workflow_ref"] == "#{repository}/.github/workflows/authenticated-plan.yml@#{claim['ref']}" &&
      claim["sub"] == "repo:#{repository}:environment:terraform-plan"
  else
    main_tuples.values.any? do |identity, environment, workflow|
      claim["requested_identity"] == identity && claim["ref"] == "refs/heads/main" &&
        claim["workflow_ref"] == "#{repository}/.github/workflows/#{workflow}@refs/heads/main" &&
        claim["sub"] == "repo:#{repository}:environment:#{environment}"
    end
  end
end

%w[identity environment workflow_ref ref subject principal].each do |field|
  abort "github_workload_identity_subjects is missing #{field}" unless outputs.match?(/^\s+#{field}\s+=/)
end
abort "missing PR base-ref mapping" unless main.include?('"attribute.base_ref"     = "assertion.base_ref"')
abort "missing dedicated main rollout workflow trust" unless main.include?("platform-rollout.yml@refs/heads/main")
abort "repository-wide principalSet is forbidden" if main.include?("principalSet://")

failures = fixtures.reject { |claim| allows.call(claim) == claim.fetch("expected") }
abort "OIDC claim fixtures failed: #{failures.map { |claim| claim['name'] }.join(', ')}" unless failures.empty?

positive = fixtures.count { |claim| claim["expected"] }
negative = fixtures.length - positive
puts "GitHub OIDC trust fixtures: PASS (#{positive} allow, #{negative} deny)"
