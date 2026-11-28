#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "yaml"

type, path = ARGV
abort "usage: validate-operation-request.rb <onboarding|data-refresh> <request.yaml>" unless type && path
request = YAML.safe_load(File.read(path, encoding: "UTF-8"), permitted_classes: [], aliases: false)
abort "request must be a mapping" unless request.is_a?(Hash)

common = %w[request_id action customer_id]
schemas = {
  "onboarding" => common + %w[environment project_id db_cluster database owner schemas password_secret],
  "data-refresh" => common + %w[source_environment target_environment source_project_id target_project_id source_host target_host database source_password_secret target_password_secret masking_sql masking_assertion_sql transfer_uri uat_application uat_cluster_name uat_cluster_region]
}
required = schemas.fetch(type) { abort "unsupported request type" }
abort "request keys differ from schema" unless request.keys.sort == required.sort
abort "action must equal #{type}" unless request["action"] == type
abort "invalid request_id" unless request["request_id"].to_s.match?(/\A[a-z][a-z0-9-]{2,62}\z/)
abort "invalid customer_id" unless request["customer_id"].to_s.match?(/\A[a-z][a-z0-9-]{2,31}\z/)

if type == "onboarding"
  abort "invalid environment" unless %w[dev stage uat prod].include?(request["environment"])
  abort "schemas must be a non-empty identifier list" unless request["schemas"].is_a?(Array) && !request["schemas"].empty? && request["schemas"].all? { |s| s.match?(/\A[a-z][a-z0-9_]{2,62}\z/) }
else
  abort "data refresh must be prod to uat" unless request["source_environment"] == "prod" && request["target_environment"] == "uat"
  abort "data refresh database must equal customer_id" unless request["database"] == request["customer_id"]
  %w[masking_sql masking_assertion_sql].each do |key|
    value = request[key].to_s
    abort "#{key} must stay below automation/masking" unless value.match?(%r{\Aautomation/masking/[a-zA-Z0-9_.-]+\.sql\z})
  end
  abort "transfer_uri must be a customer-scoped GCS prefix" unless request["transfer_uri"].to_s.match?(%r{\Ags://[a-z0-9][a-z0-9._-]+/(?:[^\s]+/)?#{Regexp.escape(request['customer_id'])}/?\z})
end

puts JSON.generate(request)
