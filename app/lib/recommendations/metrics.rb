# frozen_string_literal: true

module Recommendations
  # Emits algorithmic feed metrics to the prometheus_exporter collector
  # (Mastodon::PrometheusExporter::RecommendationsCollector). No-op when the
  # exporter is not loaded — metrics must never raise.
  module Metrics
    TYPE = 'recommendations'

    def self.record_algo_candidate(result:)
      send_metric(metric: 'algo_candidate', result: result)
    end

    def self.record_signal(signal_type:, interaction_type:)
      send_metric(metric: 'signal_record', signal_type: signal_type, interaction_type: interaction_type)
    end

    def self.record_algo_score(score:)
      send_metric(metric: 'algo_score', score: score)
    end

    def self.send_metric(payload)
      return unless ENV['MASTODON_PROMETHEUS_EXPORTER_ENABLED'] == 'true' &&
                    defined?(::PrometheusExporter::Client) &&
                    ::PrometheusExporter::Client.default

      ::PrometheusExporter::Client.default.send_json(payload.merge(type: TYPE))
    rescue
      # Intentionally swallowed — telemetry must not affect application flow
    end
    private_class_method :send_metric
  end
end
