#!/usr/bin/env ruby
# frozen_string_literal: true

require "ipaddr"
require "json"
require "yaml"

abort "usage: render-edge-metadata.rb CLUSTER_METADATA_YAML EDGE_INPUT_JSON" unless ARGV.length == 2

document = YAML.load_file(ARGV.fetch(0))
input = JSON.parse(File.read(ARGV.fetch(1)))
metadata = document.fetch("metadata")
labels = metadata.fetch("labels")
annotations = metadata.fetch("annotations")

abort "edge owner must be a production workload cluster" unless labels.values_at(
  "platform.example.com/environment", "platform.example.com/role"
) == ["prod", "workload"]

project_id = annotations.fetch("platform.example.com/project-id")
public_dns_project = annotations.fetch("platform.example.com/public-dns-project-id")
public_dns_zone = annotations.fetch("platform.example.com/public-dns-zone")
public_dns_suffix = annotations.fetch("platform.example.com/public-dns-suffix")
abort "public DNS metadata is incomplete" if [public_dns_project, public_dns_zone, public_dns_suffix].any?(&:empty?)
abort "public DNS suffix must be absolute" unless public_dns_suffix.end_with?(".")

certificate_map = input.fetch("certificate_map_ref")
expected_prefix = "projects/#{project_id}/locations/global/certificateMaps/"
abort "certificate map must be a full reference in the edge project" unless certificate_map.start_with?(expected_prefix) && certificate_map.length > expected_prefix.length

load_balancer_ip = input["load_balancer_ip"]
address_ready = !load_balancer_ip.nil? && !load_balancer_ip.empty?
if address_ready
  address = IPAddr.new(load_balancer_ip)
  abort "load balancer address must be IPv4" unless address.ipv4?
  forbidden = %w[
    0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16
    172.16.0.0/12 192.0.0.0/24 192.0.2.0/24 192.168.0.0/16
    198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/4 240.0.0.0/4
  ].map { |cidr| IPAddr.new(cidr) }
  abort "load balancer address is not a deployable public IPv4 address" if forbidden.any? { |cidr| cidr.include?(address) }
end

labels["platform.example.com/edge-owner"] = "true"
labels["platform.example.com/edge-address-ready"] = address_ready.to_s
annotations["platform.example.com/edge-certificate-map-ref"] = certificate_map
annotations["platform.example.com/edge-product-a-wildcard"] = "*.product-a.#{public_dns_suffix.delete_suffix('.')}"
if address_ready
  annotations["platform.example.com/edge-load-balancer-ip"] = load_balancer_ip
else
  annotations.delete("platform.example.com/edge-load-balancer-ip")
end

puts YAML.dump(document).sub(/\A---\s*\n/, "")
