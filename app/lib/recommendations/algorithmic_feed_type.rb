# frozen_string_literal: true

module Recommendations
  # Custom feed type for algorithmic feeds. Candidates that pass the pipeline
  # are staged in a pending queue; Recommendations::AlgorithmicFeedWorker scores
  # them in batches and promotes the best into the feed.
  class AlgorithmicFeedType < ::CustomFeeds::FeedTypes::Base
    include Redisable

    def self.key
      'algorithmic'
    end

    def self.extra_phases
      %w(algorithm algorithmic_filter)
    end

    # Redis sorted set: score = unix arrival timestamp, member = status_id.
    # @param [Integer] list_id
    # @return [String]
    def self.pending_key(list_id)
      "feed:algo:#{list_id}:pending"
    end

    def deliver(config, status)
      enqueue(config.list_id, status.id)
      'enqueued'
    end

    def cleanup(list_id)
      redis.del(self.class.pending_key(list_id))
    end

    # Add a status to the pending queue unless already present. Caps the queue
    # at FeedManager::MAX_ITEMS, evicting the oldest entry on overflow.
    # @param [Integer] list_id
    # @param [Integer] status_id
    # @return [void]
    def enqueue(list_id, status_id)
      pkey = self.class.pending_key(list_id)

      if redis.zscore(pkey, status_id)
        Rails.logger.debug { "Recommendations: status #{status_id} already pending for list #{list_id}, skipping" }
        return
      end

      redis.zpopmin(pkey) if redis.zcard(pkey) >= ::FeedManager::MAX_ITEMS
      redis.zadd(pkey, Time.now.to_i, status_id)
    end

    # Pop up to `limit` candidates younger than `max_age_hours`, oldest first.
    # Older entries are dropped without scoring.
    # @param [Integer] list_id
    # @param [Integer] limit
    # @param [Integer] max_age_hours
    # @return [Array<Status>]
    def dequeue(list_id, limit:, max_age_hours:)
      pkey = self.class.pending_key(list_id)
      redis.zremrangebyscore(pkey, '-inf', Time.now.to_i - (max_age_hours * 3600))

      ids = redis.zpopmin(pkey, limit).map { |member, _score| member.to_i }
      return [] if ids.empty?

      Status.where(id: ids).to_a
    end
  end
end
