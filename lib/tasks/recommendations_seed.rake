# frozen_string_literal: true

# Fork-only development seed: the gem's example feeds plus an algorithmic feed
# with signals and candidate posts for testing Recommendations::AffinityScore.

namespace :dev do
  desc 'Seed example custom feeds (via the gem) plus an algorithmic test feed for the admin account. Safe to run multiple times.'
  task seed_custom_feeds: :environment do
    Rake::Task['mastodon_custom_feeds:dev:seed'].invoke

    admin_user = User.find_by(email: 'admin@localhost') || User.admins.first
    abort 'Could not find admin user. Run bin/setup first.' unless admin_user

    admin_account = admin_user.account
    cf_manager    = CustomFeeds::FeedManager.instance
    algo_type     = Recommendations::AlgorithmicFeedType.new

    Chewy.strategy(:mastodon) do
      # -----------------------------------------------------------------------
      # Algorithmic feed (fork-only)
      # Uses AffinityScore to rank candidates. The admin account has positive
      # signals for the #algorithmtest tag (seeded below), so posts carrying
      # that tag score high and should be promoted. Posts without the tag (or
      # from an unknown author) score near zero and fail the min_score filter.
      # -----------------------------------------------------------------------

      algo_poster = Account.create_with(
        username: 'algo_test_poster',
        display_name: 'Algorithm Test Poster',
        note: 'Demo account whose posts feed the algorithmic feed test.'
      ).find_or_create_by!(id: 12_000_000)

      algo_poster_user = User.create_with(
        account_id: algo_poster.id,
        agreement: true,
        password: SecureRandom.hex,
        email: ENV.fetch('TEST_DATA_ALGO_EMAIL', 'algo_test_poster@localhost'),
        confirmed_at: Time.now.utc,
        approved: true,
        bypass_registration_checks: true
      ).find_or_create_by!(id: 12_000_000)
      algo_poster_user.mark_email_as_confirmed!
      algo_poster_user.approve!

      # Unknown poster — no prior signals from admin
      unknown_poster = Account.create_with(
        username: 'algo_unknown_poster',
        display_name: 'Unknown Algorithm Poster',
        note: 'Posts from this account have no signal history — used to test near-zero scoring.'
      ).find_or_create_by!(id: 12_000_001)

      unknown_poster_user = User.create_with(
        account_id: unknown_poster.id,
        agreement: true,
        password: SecureRandom.hex,
        email: ENV.fetch('TEST_DATA_ALGO_UNKNOWN_EMAIL', 'algo_unknown_poster@localhost'),
        confirmed_at: Time.now.utc,
        approved: true,
        bypass_registration_checks: true
      ).find_or_create_by!(id: 12_000_001)
      unknown_poster_user.mark_email_as_confirmed!
      unknown_poster_user.approve!

      Follow.find_or_create_by!(account: admin_account, target_account: algo_poster)
      Follow.find_or_create_by!(account: admin_account, target_account: unknown_poster)

      algo_list = List.create_with(title: 'Algorithm Test').find_or_create_by!(account: admin_account, title: 'Algorithm Test')
      ListAccount.find_or_create_by!(list: algo_list, account: algo_poster)
      ListAccount.find_or_create_by!(list: algo_list, account: unknown_poster)

      algo_config = CustomFeedConfig.find_or_create_by!(list: algo_list, account: admin_account) do |c|
        c.feed_type = 'algorithmic'
        c.enabled   = true
      end
      # Ensure feed_type is set even if the config pre-existed as standard
      algo_config.update!(feed_type: 'algorithmic') unless algo_config.feed_type == 'algorithmic'

      [
        # Source: followed accounts (routed to pending queue for algorithmic feeds)
        { phase: 'source',             step_type: 'followed_posts',
          position: 0, options: {} },
        # Algorithm: affinity score with a small batch size for easy testing
        { phase: 'algorithm',          step_type: 'affinity_score',
          position: 0, options: { 'batch_size' => 20, 'max_pending_age_hours' => 48 } },
        # Gate: wait until at least 2 signal records exist (we seed 2: tag + account)
        { phase: 'algorithmic_filter', step_type: 'min_signals',
          position: 0, options: { 'count' => 2 } },
        # Score threshold: only promote posts with score >= 5.0
        # should_show posts score ~12.0 × time_factor; should_not posts score ~0.0.
        { phase: 'algorithmic_filter', step_type: 'min_score',
          position: 1, options: { 'threshold' => 5.0 } },
        # Cap promotions per run
        { phase: 'algorithmic_filter', step_type: 'top_k_per_batch',
          position: 2, options: { 'k' => 10 } },
        { phase: 'overflow_strategy',  step_type: 'oldest_first',
          position: 0, options: {} },
      ].each do |attrs|
        step = CustomFeedStep.find_or_initialize_by(
          custom_feed_config: algo_config, phase: attrs[:phase], step_type: attrs[:step_type]
        )
        step.position = attrs[:position]
        step.options  = attrs[:options]
        step.save!
      end

      # -- Signal seeding -------------------------------------------------------
      # Simulate the admin having reblogged 3 posts tagged #algorithmtest from
      # algo_poster. algo_poster is a local account so no domain signal is created
      # (domain signals are only meaningful for remote accounts — see AffinityScore
      # and SignalWorker). This produces:
      #   tag:algorithmtest    weight = 3 × 2.0 = 6.0   (3 boosts)
      #   account:<id>         weight = 3 × 2.0 = 6.0
      # Total signal records: 2 (min_signals is set to 2 to match)
      #
      # Expected scores:
      #   should_show_first  tag(6.0) + account(6.0) ≈ 12.0 × time_factor  → PASS  min_score: 5.0
      #   should_show_second  tag(6.0) + tag(0) + account(6.0) ≈ 12.0       → PASS
      #   should_not_first   no tag match, no account match → 0.0           → FAIL
      #   should_not_second   no tag match, no account match → 0.0           → FAIL

      # Clear any stale domain signal from a previous seed run
      RecommendationSignal.where(
        account: admin_account, signal_type: 'domain', entity_id: ''
      ).delete_all

      signal_base_weight = 3 * 2.0 # 3 reblogs × reblog weight

      [
        { signal_type: 'tag',     entity_id: 'algorithmtest',     weight: signal_base_weight },
        { signal_type: 'account', entity_id: algo_poster.id.to_s, weight: signal_base_weight },
      ].each do |attrs|
        RecommendationSignal.upsert(
          attrs.merge(
            account_id: admin_account.id,
            observation_count: 3,
            last_observed_at: Time.current,
            created_at: Time.current,
            updated_at: Time.current
          ),
          on_duplicate: Arel.sql(
            'weight = EXCLUDED.weight, ' \
            'observation_count = EXCLUDED.observation_count, ' \
            'last_observed_at = EXCLUDED.last_observed_at, ' \
            'updated_at = EXCLUDED.updated_at'
          ),
          unique_by: :idx_rec_signals_lookup
        )
      end

      signal_count = RecommendationSignal.where(account: admin_account).count

      # -- Posts that SHOULD be promoted (score >> threshold) -------------------
      # Tagged #algorithmtest by the known poster → high tag + account affinity.

      should_show_first = Status.create_with(
        text: '[SHOULD SHOW] High-signal post: tagged #algorithmtest by a known author. ' \
              'Score = tag_affinity + account_affinity. Should pass min_score filter.',
        account: algo_poster,
        visibility: :public
      ).find_or_create_by!(id: 12_000_100)
      ProcessHashtagsService.new.call(should_show_first)
      # Manually attach tag in case ProcessHashtags missed the inline #tag
      algo_tag = Tag.find_or_create_by!(name: 'algorithmtest')
      should_show_first.tags << algo_tag unless should_show_first.tags.include?(algo_tag)

      should_show_second = Status.create_with(
        text: '[SHOULD SHOW] Another high-signal post. #algorithmtest #fedidev ' \
              'Two matching tags means even higher score.',
        account: algo_poster,
        visibility: :public
      ).find_or_create_by!(id: 12_000_101)
      ProcessHashtagsService.new.call(should_show_second)
      should_show_second.tags << algo_tag unless should_show_second.tags.include?(algo_tag)

      # -- Posts that should NOT be promoted (score < threshold) ----------------

      # Known author but no matching tag → only account affinity, still scores
      # 6.0 * time_factor which is above the threshold. To make a "should not
      # show" post from the known author, use a tag the admin has NEGATIVE
      # (zero) affinity for. Score = account_affinity alone ≈ 6.0 — which
      # actually passes. So instead we use the unknown poster with an unrelated
      # tag. Score ≈ 0.0.
      should_not_first = Status.create_with(
        text: '[SHOULD NOT SHOW] Unknown author, unrelated tag #unrelated. ' \
              'No signal history → score ≈ 0, fails min_score: 1.0.',
        account: unknown_poster,
        visibility: :public
      ).find_or_create_by!(id: 12_000_200)
      ProcessHashtagsService.new.call(should_not_first)

      should_not_second = Status.create_with(
        text: '[SHOULD NOT SHOW] Unknown author, no tags. Score = 0.0.',
        account: unknown_poster,
        visibility: :public
      ).find_or_create_by!(id: 12_000_201)

      # -- Load all test posts into the pending queue ---------------------------
      # Clear both the feed and pending queue first so re-runs start clean.
      RedisConnection.with do |r|
        r.del(cf_manager.key(algo_list.id))
        r.del(Recommendations::AlgorithmicFeedType.pending_key(algo_list.id))
        r.del(cf_manager.inserted_at_key(algo_list.id))
      end

      should_show = [should_show_first, should_show_second]
      should_not  = [should_not_first, should_not_second]

      # The posts are reused across runs by fixed id; reset their age so
      # AffinityScore's time decay doesn't zero them out on later runs.
      (should_show + should_not).each do |status|
        status.update_columns(created_at: Time.current)
        algo_type.deliver(algo_config, status)
      end

      pending_size = RedisConnection.with { |r| r.zcard(Recommendations::AlgorithmicFeedType.pending_key(algo_list.id)) }

      puts "\n=== Algorithm Test (algorithmic feed) ==="
      puts "  List          ##{algo_list.id} '#{algo_list.title}'"
      puts "  Config        ##{algo_config.id} (feed_type: #{algo_config.feed_type})"
      puts "  Signals       #{signal_count} records for @#{admin_account.username}"
      puts "  Signal detail tag:algorithmtest=#{signal_base_weight}, " \
           "account:#{algo_poster.id}=#{signal_base_weight}"
      puts "  Pending queue #{pending_size} posts (#{should_show.size} should show, #{should_not.size} should not)"
      puts "  min_score     5.0  (should-show score ~#{(signal_base_weight * 2).round(1)} × time_factor, should-not ~0.0)"
      puts "  URL           http://localhost:3000/lists/#{algo_list.id}"
      puts "\n  Run the algorithm worker to promote posts:"
      puts "  bin/rails runner 'Recommendations::AlgorithmicFeedWorker.new.perform(#{algo_config.id})'"
      puts '  (or wait for the 5-minute Sidekiq scheduler to fire)'

      # Optionally run the worker inline when ALGO_FEED_RUN_WORKER=1 is set.
      if ENV['ALGO_FEED_RUN_WORKER'] == '1'
        puts "\n  Running AlgorithmicFeedWorker inline..."
        Recommendations::AlgorithmicFeedWorker.new.perform(algo_config.id)
        feed_size = RedisConnection.with { |r| r.zcard(cf_manager.key(algo_list.id)) }
        promoted_ids = RedisConnection.with { |r| r.zrange(cf_manager.key(algo_list.id), 0, -1) }.map(&:to_i)
        puts "  Promoted #{feed_size} post(s) to the feed: #{promoted_ids.inspect}"
        puts "  Expected: #{should_show.map(&:id).inspect}"
      end
    end

    puts "
Done. Visit http://localhost:3000 and check the Lists column."
  end
end
