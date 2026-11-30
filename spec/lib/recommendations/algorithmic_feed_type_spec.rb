# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Recommendations::AlgorithmicFeedType do
  let(:account) { Fabricate(:account) }
  let(:list)    { Fabricate(:list, account: account) }
  let(:config)  { CustomFeedConfig.create!(account: account, list: list, feed_type: 'algorithmic') }
  let(:pending) { described_class.pending_key(list.id) }

  it 'is registered with the gem and allows algorithm phases' do
    expect(config.feed_type_handler).to be_a described_class
    expect(CustomFeedStep.valid_phases).to include('algorithm', 'algorithmic_filter')
  end

  it 'stages delivered statuses instead of pushing them' do
    status = Fabricate(:status)

    expect(subject.deliver(config, status)).to eq 'enqueued'
    expect(redis.zscore(pending, status.id)).to be_present
    expect(redis.zscore(CustomFeeds::FeedManager.instance.key(list.id), status.id)).to be_nil
  end

  it 'dequeues fresh candidates and drops stale ones' do
    fresh = Fabricate(:status)
    stale = Fabricate(:status)
    redis.zadd(pending, Time.now.to_i, fresh.id)
    redis.zadd(pending, 3.days.ago.to_i, stale.id)

    expect(subject.dequeue(list.id, limit: 10, max_age_hours: 48)).to eq [fresh]
    expect(redis.zcard(pending)).to eq 0
  end

  it 'removes the pending queue when the config is destroyed' do
    subject.deliver(config, Fabricate(:status))
    config.destroy!

    expect(redis.exists?(pending)).to be false
  end

  it 'records interaction signals through the gem hook' do
    allow(Recommendations::SignalWorker).to receive(:perform_async)
    status = Fabricate(:status)

    Favourite.create!(account: account, status: status)

    expect(Recommendations::SignalWorker).to have_received(:perform_async).with('favourite', status.id, account.id)
  end
end
