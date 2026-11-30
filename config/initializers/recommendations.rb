# frozen_string_literal: true

# Algorithmic feeds for this fork, built on the mastodon-custom-feeds gem's
# extension points. Everything fork-specific is wired here so that Mastodon's
# own routes, schedule and Prometheus files stay unmodified.

Rails.application.config.to_prepare do
  Recommendations::Algorithms::AffinityScore.register!
  Recommendations::AlgorithmicFeedType.register!

  CustomFeeds::Interactions.subscribe(:recommendation_signals) do |interaction_type, status_id, account_id|
    Recommendations::SignalWorker.perform_async(interaction_type, status_id, account_id)
  end
end

Rails.application.routes.prepend do
  namespace :api, format: false do
    namespace :v1 do
      resources :recommendation_signals, only: [:index, :update, :destroy] do
        collection do
          delete :destroy_all, action: :destroy_all
        end
      end
    end
  end

  namespace :admin do
    resources :recommendation_signals, only: [:index] do
      collection do
        post :resubmit
        post :run_feed
      end
    end
  end

  get '/custom_feeds/signals', to: 'home#index'
end

Sidekiq.configure_server do |config|
  schedule = ((config[:scheduler] ||= {})[:schedule] ||= {})
  schedule['recommendations_algorithmic_feeds'] ||= {
    'every' => '5m',
    'class' => 'Recommendations::ScheduleAlgorithmicFeedsWorker',
    'queue' => 'scheduler',
  }

  if ENV['MASTODON_PROMETHEUS_EXPORTER_ENABLED'] == 'true'
    require 'prometheus_exporter'
    require 'mastodon/sidekiq_job_timing_middleware'

    # Last-run time of each CustomFeeds/Recommendations job, so stalled scheduled jobs show up
    config.server_middleware do |chain|
      chain.add Mastodon::SidekiqJobTimingMiddleware
    end
  end
end

if MastodonCustomFeeds::Engine.prometheus_local?
  require 'mastodon/prometheus_exporter/recommendations_collector'
  MastodonCustomFeeds::Engine.prometheus_collectors << Mastodon::PrometheusExporter::RecommendationsCollector.new
end
