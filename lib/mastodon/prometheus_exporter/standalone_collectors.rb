# frozen_string_literal: true

# Entry point for a standalone prometheus_exporter (MASTODON_PROMETHEUS_EXPORTER_LOCAL unset):
#   bundle exec prometheus_exporter --type-collector lib/mastodon/prometheus_exporter/standalone_collectors.rb
# The exporter registers every TypeCollector this file loads. The gem's collector is
# required by name because its path under vendor/bundle changes with each gem revision.

require 'mastodon_custom_feeds/prometheus_collector'
require_relative 'recommendations_collector'
