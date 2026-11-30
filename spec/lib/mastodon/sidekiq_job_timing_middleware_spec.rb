# frozen_string_literal: true

require 'rails_helper'
require 'prometheus_exporter/client'
require 'mastodon/sidekiq_job_timing_middleware'

RSpec.describe Mastodon::SidekiqJobTimingMiddleware do
  subject { described_class.new(client:) }

  let(:client) { instance_double(PrometheusExporter::Client, send_json: true) }

  def run(class_name, &block)
    block ||= proc {}
    subject.call(Object.new, { 'class' => class_name }, 'default', &block)
  end

  describe '#call' do
    it 'reports success for CustomFeeds jobs' do
      run('CustomFeeds::TimeBasedRemovalWorker')

      expect(client).to have_received(:send_json).with(
        type: 'recommendations',
        metric: 'job_last_run',
        job_name: 'CustomFeeds::TimeBasedRemovalWorker',
        result: 'success',
        value: instance_of(Float)
      )
    end

    it 'reports success for Recommendations jobs' do
      run('Recommendations::SignalWorker')

      expect(client).to have_received(:send_json)
        .with(hash_including(job_name: 'Recommendations::SignalWorker', result: 'success'))
    end

    it 'uses the wrapped class name for ActiveJob jobs' do
      subject.call(Object.new, { 'class' => 'Sidekiq::ActiveJob::Wrapper', 'wrapped' => 'CustomFeeds::FeedInsertWorker' }, 'default') { nil }

      expect(client).to have_received(:send_json)
        .with(hash_including(job_name: 'CustomFeeds::FeedInsertWorker'))
    end

    it 'returns the result of the job' do
      expect(run('CustomFeeds::FeedInsertWorker') { :done }).to eq :done
    end

    it 'reports failure and re-raises when the job raises' do
      expect { run('CustomFeeds::FeedInsertWorker') { raise ArgumentError, 'boom' } }
        .to raise_error(ArgumentError, 'boom')

      expect(client).to have_received(:send_json)
        .with(hash_including(job_name: 'CustomFeeds::FeedInsertWorker', result: 'failure'))
      expect(client).to_not have_received(:send_json).with(hash_including(result: 'success'))
    end

    it 'reports nothing for other jobs' do
      run('LinkCrawlWorker')
      run('ActivityPub::DeliveryWorker')

      expect(client).to_not have_received(:send_json)
    end

    it 'does not fail the job when reporting fails' do
      allow(client).to receive(:send_json).and_raise(Errno::ECONNREFUSED)

      expect(run('CustomFeeds::FeedInsertWorker') { :done }).to eq :done
    end
  end
end
