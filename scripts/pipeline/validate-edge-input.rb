#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"

abort "usage: validate-edge-input.rb phase-one EDGE_INPUT_JSON" unless ARGV.length == 2
abort "only phase-one operator input is accepted" unless ARGV.fetch(0) == "phase-one"

input = JSON.parse(File.read(ARGV.fetch(1)))
valid = input.is_a?(Hash) &&
        input.keys == ["certificate_map_ref"] &&
        input.fetch("certificate_map_ref", nil).is_a?(String) &&
        !input.fetch("certificate_map_ref").empty?

abort "phase-one edge input must contain only a non-empty certificate_map_ref" unless valid
