# frozen_string_literal: true

# Type collector for algorithmic feed and job-timing metrics (type:
# 'recommendations'). Standard custom feed metrics are collected by the
# mastodon-custom-feeds gem's own collector. Has NO Rails dependencies so it
# can also be loaded with --type-collector by a standalone exporter.

require 'prometheus_exporter'
require 'prometheus_exporter/server'

module Mastodon
  module PrometheusExporter
    class RecommendationsCollector < ::PrometheusExporter::Server::TypeCollector
      def initialize
        super
        @algo_candidates = ::PrometheusExporter::Metric::Counter.new(
          'custom_feed_algo_candidates_total',
          'Algorithmic feed candidate outcomes (promoted vs filtered)'
        )
        @signals = ::PrometheusExporter::Metric::Counter.new(
          'recommendation_signal_records_total',
          'Recommendation signals recorded per interaction type and signal type'
        )
        @algo_score = ::PrometheusExporter::Metric::Histogram.new(
          'custom_feed_algo_score',
          'Affinity score distribution for posts reaching the pipeline filter after score threshold',
          buckets: [0.01, 0.05, 0.1, 0.25, 0.5, 1.0, 2.0, 5.0]
        )
        @job_last_run = ::PrometheusExporter::Metric::Gauge.new(
          'custom_feed_job_last_run_timestamp_seconds',
          'Unix time a CustomFeeds or Recommendations job last finished, by job and result'
        )
      end

      def type
        'recommendations'
      end

      def collect(obj)
        case obj['metric']
        when 'algo_candidate'
          @algo_candidates.observe(1, 'result' => obj['result'])
        when 'signal_record'
          @signals.observe(1, 'signal_type' => obj['signal_type'], 'interaction_type' => obj['interaction_type'])
        when 'algo_score'
          @algo_score.observe(obj['score'].to_f)
        when 'job_last_run'
          @job_last_run.observe(obj['value'].to_f, 'job_name' => obj['job_name'], 'result' => obj['result'])
        end
      end

      def metrics
        [@algo_candidates, @signals, @algo_score, @job_last_run]
      end
    end
  end
end
