#!/usr/bin/env ruby
# frozen_string_literal: true

require "pathname"

root = Pathname.new(__dir__).join("../..").realpath
workflow_files = Dir.glob(root.join(".github/workflows/*.{yml,yaml}")).sort
failures = []
uses_pattern = /^\s*uses:\s*([^\s#]+)(?:\s+#\s*(.+))?\s*$/
immutable_action_pattern = %r{\A[^@\s]+@[0-9a-f]{40}\z}
version_comment_pattern = /\Av\d+(?:\.\d+){0,2}(?:[-+][0-9A-Za-z.-]+)?\z/

workflow_files.each do |path|
  File.foreach(path).with_index(1) do |line, line_number|
    match = line.match(uses_pattern)
    next unless match

    reference = match[1]
    next if reference.start_with?("./")

    failures << "#{Pathname.new(path).relative_path_from(root)}:#{line_number}: action is not pinned to a 40-character lowercase commit SHA" unless reference.match?(immutable_action_pattern)
    failures << "#{Pathname.new(path).relative_path_from(root)}:#{line_number}: pinned action must retain a version comment such as # v4.2.2" unless match[2]&.strip&.match?(version_comment_pattern)
  end
end

abort "action pin validation failed:\n#{failures.join("\n")}" unless failures.empty?
abort "validator self-test failed" if "owner/action@v4".match?(immutable_action_pattern)

puts "Validated immutable commit pins and release comments for all third-party workflow actions."
