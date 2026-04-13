# frozen_string_literal: true

# Adds the feed_type column to custom_feed_configs for the personal fork's
# algorithmic feed feature. The mastodon-custom-feeds gem creates the base
# custom_feed_configs table without this column; this fork adds it separately.
class AddFeedTypeToCustomFeedConfigs < ActiveRecord::Migration[7.2]
  def change
    return if column_exists?(:custom_feed_configs, :feed_type)

    add_column :custom_feed_configs, :feed_type, :string, null: false, default: 'standard'
    add_index  :custom_feed_configs, :feed_type
  end
end
