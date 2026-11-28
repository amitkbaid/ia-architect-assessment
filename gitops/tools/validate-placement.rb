#!/usr/bin/env ruby
# frozen_string_literal: true

require "optparse"
require "yaml"

options = {root: ".", self_test: nil}
OptionParser.new do |parser|
  parser.on("--root PATH") { |value| options[:root] = value }
  parser.on("--self-test PATH") { |value| options[:self_test] = value }
end.parse!

root = File.expand_path(options.fetch(:root))
gitops_root = File.join(root, "gitops", "environments")

clusters = {}
Dir.glob(File.join(gitops_root, "**", "cluster-reference.yaml")).each do |path|
  match = path.match(%r{/environments/([^/]+)/rings/(ring-\d+)/cells/(cell-\d+)/cluster-reference\.yaml$})
  next unless match
  document = YAML.load_file(path)
  labels = document.fetch("metadata").fetch("labels")
  tuple = {
    "environment" => match[1], "ring" => match[2], "cell" => match[3],
    "cluster_id" => document.fetch("data").fetch("name"), "path" => path
  }
  tuple["labels"] = labels
  clusters[tuple.fetch("cluster_id")] = tuple
end

placements = []
Dir.glob(File.join(gitops_root, "**", "customers", "*", "customer.yaml")).each do |path|
  match = path.match(%r{/environments/([^/]+)/rings/(ring-\d+)/cells/(cell-\d+)/clusters/([^/]+)/customers/([^/]+)/customer\.yaml$})
  next unless match
  data = YAML.load_file(path)
  placements << {
    "environment" => match[1], "ring" => match[2], "cell" => match[3],
    "cluster_id" => match[4], "customer" => match[5], "path" => path,
    "declared" => data
  }
end

products = []
Dir.glob(File.join(gitops_root, "**", "customers", "*", "products", "*.yaml")).each do |path|
  match = path.match(%r{/environments/([^/]+)/rings/(ring-\d+)/cells/(cell-\d+)/clusters/([^/]+)/customers/([^/]+)/products/([^/]+)\.yaml$})
  next unless match
  data = YAML.load_file(path)
  products << {
    "environment" => match[1], "ring" => match[2], "cell" => match[3],
    "cluster_id" => match[4], "customer" => match[5], "product" => match[6],
    "frontend_tag" => data.fetch("frontendTag"), "path" => path
  }
end

cohorts = Hash.new { |hash, key| hash[key] = [] }
Dir.glob(File.join(gitops_root, "**", "edge", "url-map.yaml")).each do |path|
  document = YAML.load_file(path)
  Array(document.dig("spec", "hostRule")).each do |rule|
    Array(rule.fetch("hosts")).each { |host| cohorts[host] << rule.fetch("pathMatcher") }
  end
end

plain_cohorts = cohorts.each_with_object({}) { |(host, matchers), result| result[host] = matchers }
model = {"clusters" => clusters, "placements" => placements, "products" => products, "cohorts" => plain_cohorts}

validate = lambda do |subject|
  errors = []
  subject.fetch("clusters").each_value do |cluster|
    labels = cluster.fetch("labels")
    %w[environment ring cell].each do |field|
      label = labels["platform.example.com/#{field == 'cluster_id' ? 'cluster-id' : field}"]
      errors << ["invalid_cluster_tuple", cluster.fetch("path")] unless label == cluster.fetch(field)
    end
    expected_id = labels["platform.example.com/cluster-id"]
    errors << ["invalid_cluster_tuple", cluster.fetch("path")] unless expected_id == cluster.fetch("cluster_id")
  end

  subject.fetch("placements").each do |placement|
    declared = placement.fetch("declared")
    tuple = subject.fetch("clusters")[placement.fetch("cluster_id")]
    errors << ["invalid_cluster_tuple", placement.fetch("path")] unless tuple &&
      %w[environment ring cell].all? { |field| tuple.fetch(field) == placement.fetch(field) } &&
      declared.fetch("clusterId") == placement.fetch("cluster_id") &&
      declared.fetch("customer") == placement.fetch("customer")
  end

  subject.fetch("placements").group_by { |item| [item.fetch("environment"), item.fetch("customer")] }.each_value do |items|
    locations = items.map { |item| item.fetch("cluster_id") }.uniq
    errors << ["duplicate_customer_placement", items.map { |item| item.fetch("path") }.join(",")] if locations.length > 1
  end

  subject.fetch("placements").group_by { |item| [item.fetch("environment"), item.fetch("ring"), item.fetch("cell")] }.each_value do |items|
    customers = items.map { |item| item.fetch("customer") }.uniq
    errors << ["cell_capacity_exceeded", items.first.fetch("cell")] if customers.length > 25
  end

  subject.fetch("products").each do |product|
    next unless product.fetch("environment") == "prod"
    hostname = "#{product.fetch('customer')}.#{product.fetch('product')}.example.com"
    matchers = subject.fetch("cohorts").fetch(hostname, [])
    errors << ["invalid_host_cohort_count", hostname] unless matchers.length == 1
    errors << ["host_cohort_tag_mismatch", hostname] if matchers.length == 1 && !matchers.first.end_with?(product.fetch("frontend_tag"))

    route_path = File.join(
      gitops_root, product.fetch("environment"), "rings", product.fetch("ring"), "cells", product.fetch("cell"),
      "clusters", product.fetch("cluster_id"), "runtime", "mesh", "#{product.fetch('customer')}-route.yaml"
    )
    unless File.exist?(route_path)
      errors << ["missing_mesh_route", route_path]
      next
    end
    route = YAML.load_file(route_path)
    errors << ["invalid_mesh_host", route_path] unless Array(route.dig("spec", "hosts")).include?(hostname)
    prefix = route.dig("spec", "http", 0, "match", 0, "uri", "prefix")
    errors << ["invalid_mesh_path", route_path] unless prefix == "/#{product.fetch('product')}/api"
    target = route.dig("spec", "http", 0, "route", 0, "destination", "host")
    expected = "#{product.fetch('customer')}-#{product.fetch('product')}.#{product.fetch('customer')}.svc.cluster.local"
    errors << ["invalid_mesh_service_dns", route_path] unless target == expected
  end
  errors
end

errors = validate.call(model)
unless errors.empty?
  warn errors.map { |code, detail| "#{code}: #{detail}" }.join("\n")
  exit 1
end
puts "GitOps placement, capacity, cohort, tuple, and mesh target checks passed"

if options[:self_test]
  fixtures = YAML.load_file(options[:self_test]).fetch("cases")
  fixtures.each do |fixture|
    mutated = Marshal.load(Marshal.dump(model))
    case fixture.fetch("mutation")
    when "duplicate_placement"
      copy = mutated.fetch("placements").first.dup
      alternate = mutated.fetch("clusters").values.find { |cluster| cluster.fetch("environment") == copy.fetch("environment") && cluster.fetch("cluster_id") != copy.fetch("cluster_id") }
      copy["cluster_id"] = alternate.fetch("cluster_id")
      copy["ring"] = alternate.fetch("ring")
      copy["cell"] = alternate.fetch("cell")
      copy["declared"] = copy.fetch("declared").merge("clusterId" => alternate.fetch("cluster_id"))
      mutated.fetch("placements") << copy
    when "invalid_cluster_tuple"
      mutated.fetch("clusters").values.first.fetch("labels")["platform.example.com/ring"] = "ring-99"
    when "over_capacity"
      base = mutated.fetch("placements").first
      26.times do |index|
        copy = base.dup
        copy["customer"] = format("synthetic%03d", index)
        copy["declared"] = base.fetch("declared").merge("customer" => copy.fetch("customer"))
        mutated.fetch("placements") << copy
      end
    when "duplicate_cohort"
      product = mutated.fetch("products").first
      host = "#{product.fetch('customer')}.#{product.fetch('product')}.example.com"
      mutated.fetch("cohorts")[host] << mutated.fetch("cohorts").fetch(host).first
    else
      abort "unknown fixture mutation #{fixture.fetch('mutation')}"
    end
    codes = validate.call(mutated).map(&:first)
    abort "fixture #{fixture.fetch('name')} did not produce #{fixture.fetch('expectedCode')}" unless codes.include?(fixture.fetch("expectedCode"))
    puts "negative fixture passed: #{fixture.fetch('name')}"
  end
end
