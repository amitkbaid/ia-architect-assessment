#!/usr/bin/env ruby
# Frozen-string-literal: true

require "pathname"
require "yaml"

root = Pathname.new(__dir__).join("../..").realpath
excluded = ["/.git/", "/.terraform/", "/.collections/", "/helm/charts/", "/templates/"]
files = Dir.glob(root.join("**/*.{yaml,yml}"), File::FNM_DOTMATCH).sort.select do |path|
  File.file?(path) && excluded.none? { |part| path.include?(part) }
end

failures = []
files.each do |path|
  begin
    YAML.parse_stream(File.read(path, encoding: "UTF-8"))
  rescue StandardError => e
    failures << "#{Pathname.new(path).relative_path_from(root)}: #{e.message}"
  end
end

unless failures.empty?
  warn "YAML parsing failed:\n#{failures.join("\n")}" 
  exit 1
end

puts "Parsed #{files.length} YAML files with Ruby/Psych."
