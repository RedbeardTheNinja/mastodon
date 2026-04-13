# frozen_string_literal: true

# The mastodon-custom-feeds gem's Engine registers all standard components
# in its own to_prepare block (sources, filters, removal/overflow strategies,
# and concerns). This initializer only registers the algorithmic extensions
# that are specific to this personal fork and are not part of the gem.

Rails.application.config.to_prepare do
  Recommendations::Algorithms::AffinityScore.register!
end
