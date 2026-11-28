#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "pathname"

root = Pathname.new(__dir__).join("../..").realpath
main = root.join("terraform/roots/platform/foundation/main.tf").read
outputs = root.join("terraform/roots/platform/foundation/outputs.tf").read
claims = JSON.parse(root.join("terraform/roots/platform/foundation/tests/fixtures/github-oidc-claims.json").read)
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
    claim["ref"]&.match?(%r{\Arefs/pull/[0-9]+/merge\z}) && claim["base_ref"] == "main" &&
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

required = {
  "subject mapping" => /"google\.subject"\s*=\s*"assertion\.sub"/,
  "base-ref mapping" => /"attribute\.base_ref"\s*=\s*"assertion\.base_ref"/,
  "PR ref restriction" => /assertion\.ref\.startsWith\('refs\/pull\/'\)/,
  "main rollout workflow" => /platform-rollout\.yml@refs\/heads\/main/,
  "exact subject principal" => %r{principal://iam\.googleapis\.com/}
}.freeze
required.each { |name, pattern| abort "WIF contract is missing #{name}" unless main.match?(pattern) }
abort "repository-wide principalSet binding is forbidden" if main.include?("principalSet://")
abort "direct workflow trust must not use job_workflow_ref" if main.include?("job_workflow_ref") || outputs.include?("job_workflow_ref")

%w[identity environment workflow_ref ref subject principal].each do |field|
  abort "WIF subject output is missing #{field}" unless outputs.match?(/^\s*#{field}\s*=/)
end

failures = claims.reject { |claim| allows.call(claim) == claim.fetch("expected") }
abort "Terraform OIDC claim fixtures disagree with Pipeline model: #{failures.map { |claim| claim['name'] }.join(', ')}" unless failures.empty?

{
  "authenticated-plan.yml" => "environment: terraform-plan",
  "platform-rollout.yml" => "environment: terraform-apply"
}.each do |workflow, fragment|
  abort "#{workflow} does not select the protected environment" unless root.join(".github/workflows", workflow).read.include?(fragment)
end

puts "Validated PR-plan/main-apply WIF boundaries (6 allow, 6 deny)."
