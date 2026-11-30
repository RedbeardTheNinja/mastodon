# frozen_string_literal: true

require 'rails_helper'
require 'mastodon/prometheus_exporter/recommendations_collector'

RSpec.describe Mastodon::PrometheusExporter::RecommendationsCollector do
  subject { described_class.new }

  describe 'job_last_run' do
    it 'exposes the last run time per job and result' do
      subject.collect('type' => 'recommendations', 'metric' => 'job_last_run', 'job_name' => 'CustomFeeds::StatsCollectorWorker', 'result' => 'success', 'value' => 1_800_000_000.5)
      subject.collect('type' => 'recommendations', 'metric' => 'job_last_run', 'job_name' => 'CustomFeeds::StatsCollectorWorker', 'result' => 'failure', 'value' => 1_799_999_000.0)

      gauge = subject.metrics.find { |m| m.name == 'custom_feed_job_last_run_timestamp_seconds' }

      expect(gauge).to_not be_nil
      expect(gauge.type).to eq 'gauge'
      expect(gauge.to_h).to eq(
        { 'job_name' => 'CustomFeeds::StatsCollectorWorker', 'result' => 'success' } => 1_800_000_000.5,
        { 'job_name' => 'CustomFeeds::StatsCollectorWorker', 'result' => 'failure' } => 1_799_999_000.0
      )
    end

    it 'keeps the latest value for a job and result' do
      2.times do |i|
        subject.collect('type' => 'recommendations', 'metric' => 'job_last_run', 'job_name' => 'CustomFeeds::FeedInsertWorker', 'result' => 'success', 'value' => 100.0 + i)
      end

      gauge = subject.metrics.find { |m| m.name == 'custom_feed_job_last_run_timestamp_seconds' }

      expect(gauge.to_h.values).to eq [101.0]
    end
  end
end
