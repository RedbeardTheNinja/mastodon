# Plan: mastodon-custom-feeds Standalone Gem

Goal: publish `mastodon-custom-feeds` as a standalone Rails Engine gem in its own GitHub repo. Any Mastodon instance can install it with a small number of changes to Mastodon source. **Algorithmic/ML feed scoring is out of scope for v0.1** — it stays in the personal fork and is not exposed by the gem.

**Local path:** `C:\Users\antyp\IdeaProjects\MastodonCustomFeeds`

---

## What v0.1 includes

| Feature                                                                                           | Notes                                                    |
| ------------------------------------------------------------------------------------------------- | -------------------------------------------------------- |
| Sources: `followed_posts`, `remote_tag_timeline`, `remote_public_timeline`                        | pull-source cadence included                             |
| Filters: `interacted_posts`, `blocked_tags`, `friends_liked`, `followed_accounts`, `home_filters` |                                                          |
| Removal strategies: `on_interaction`, `time_based`                                                |                                                          |
| Overflow strategy: `oldest_first`                                                                 |                                                          |
| Settings UI: create / edit / delete custom feeds                                                  | no algorithmic feed type in UI                           |
| New To Me migration                                                                               | migrates NTM list to a custom feed on first `db:migrate` |
| StatsD metrics                                                                                    | feed insert counts, pull source gauges                   |

## What v0.1 excludes (stays in personal fork only)

- `feed_type = 'algorithmic'` — not exposed in gem schema or UI
- `app/workers/recommendations/` — all three workers (`AlgorithmicFeedWorker`, `ScheduleAlgorithmicFeedsWorker`, `SignalWorker`)
- `favourite_concern.rb` / `status_concern.rb` `SignalWorker` calls — stripped in gem version
- `feed_manager.rb` `enqueue_candidate` / `algo_pending_key` — stripped in gem version
- `pipeline.rb` `algorithmic?` path — stripped in gem version
- `algorithm_options.tsx`, `algorithmic_filter_options.tsx` — not shipped with gem frontend
- KeyBERT service, YAML weight config, admin signals page

---

## Minimal Mastodon source changes

There is no dynamic plugin API in stock Mastodon. Required changes are:

| File                                                           | Change                                                   |
| -------------------------------------------------------------- | -------------------------------------------------------- |
| `Gemfile`                                                      | `gem 'mastodon-custom-feeds'`                            |
| `config/routes/api.rb`                                         | 1 line: `resources :custom_feeds` inside `namespace :v1` |
| `app/javascript/mastodon/features/navigation_panel/index.tsx`  | 1 nav entry                                              |
| `app/javascript/mastodon/features/ui/index.jsx`                | 1 route                                                  |
| `app/javascript/mastodon/features/ui/util/async-components.js` | 1 async-component export                                 |
| `app/javascript/mastodon/reducers/index.ts`                    | 1 reducer import + key in `combineReducers`              |

The gem ships a versioned patch file (`MASTODON_PATCHES.md`) with exact before/after diffs pinned to a Mastodon version range (e.g. `>= 4.3, < 4.5`). Each change is surgical and stable — nav entries and reducers rarely move between Mastodon releases.

**Route mounting alternative**: The Engine _can_ append routes in `config.after_initialize` via `Rails.application.routes.draw`, avoiding the one-line route change. This is acceptable for private self-hosted instances but fragile against Mastodon version bumps and harder to audit. The explicit single-line addition to `config/routes/api.rb` is preferred and documented as the standard path.

---

## Gem structure

```
mastodon-custom-feeds/
├── mastodon-custom-feeds.gemspec
├── README.md                         ← installation guide + screenshots + use cases
├── MASTODON_PATCHES.md               ← exact diffs for the 5 Mastodon source edits
├── CHANGELOG.md
├── lib/
│   ├── mastodon_custom_feeds.rb
│   └── mastodon_custom_feeds/
│       └── engine.rb
├── app/
│   ├── lib/
│   │   └── custom_feeds/
│   │       ├── feed_manager.rb           ← algo queue methods stripped
│   │       ├── pipeline.rb               ← algorithmic? path stripped
│   │       ├── feed_insert_concern.rb
│   │       ├── list_controller_concern.rb
│   │       ├── favourite_concern.rb      ← SignalWorker calls stripped
│   │       ├── status_concern.rb         ← SignalWorker calls stripped
│   │       ├── metrics.rb
│   │       ├── registerable.rb
│   │       ├── sources/
│   │       │   ├── base.rb
│   │       │   ├── followed_posts.rb
│   │       │   ├── remote_tag_timeline.rb
│   │       │   └── remote_public_timeline.rb
│   │       ├── filters/
│   │       │   ├── base.rb
│   │       │   ├── interacted_posts.rb
│   │       │   ├── blocked_tags.rb
│   │       │   ├── friends_liked.rb
│   │       │   ├── followed_accounts.rb
│   │       │   └── home_filters.rb
│   │       ├── removal_strategies/
│   │       │   ├── base.rb
│   │       │   ├── on_interaction.rb
│   │       │   └── time_based.rb
│   │       └── overflow_strategies/
│   │           ├── base.rb
│   │           └── oldest_first.rb
│   ├── models/
│   │   ├── custom_feed_config.rb
│   │   ├── custom_feed_step.rb
│   │   ├── custom_feed_pull_cursor.rb
│   │   └── custom_feeds_feed.rb
│   ├── workers/
│   │   └── custom_feeds/
│   │       ├── feed_insert_worker.rb
│   │       ├── feed_remove_worker.rb
│   │       └── pull_source_ingest_worker.rb
│   ├── controllers/
│   │   └── api/v1/custom_feeds_controller.rb
│   ├── policies/
│   │   └── custom_feed_config_policy.rb
│   ├── serializers/
│   │   └── rest/custom_feed_config_serializer.rb
│   └── javascript/mastodon/
│       ├── features/custom_feeds_settings/
│       │   ├── index.tsx
│       │   ├── components/
│       │   │   ├── custom_feed_card.tsx
│       │   │   ├── custom_feed_form.tsx
│       │   │   ├── phase_section.tsx
│       │   │   └── server_domain_input.tsx
│       │   ├── components/step_options/
│       │   │   ├── blocked_tags_options.tsx
│       │   │   ├── friends_liked_options.tsx
│       │   │   ├── on_interaction_options.tsx
│       │   │   ├── remote_public_timeline_options.tsx
│       │   │   ├── remote_tag_timeline_options.tsx
│       │   │   └── time_based_options.tsx
│       │   └── data/known_servers.ts
│       ├── actions/custom_feeds.ts
│       ├── reducers/custom_feeds.ts
│       ├── api/custom_feeds.ts
│       └── api_types/custom_feeds.ts
├── db/
│   └── migrate/
│       ├── 20260404000001_create_custom_feed_configs.rb
│       ├── 20260404000002_create_custom_feed_steps.rb
│       ├── 20260404000003_create_custom_feed_pull_cursors.rb
│       └── 20260404000004_migrate_new_to_me_to_custom_feeds.rb
├── lib/tasks/mastodon_custom_feeds/
│   └── install.rake
└── spec/
    ├── spec_helper.rb
    └── ...
```

### Schema changes from current fork

The gem migration **omits `feed_type` from `custom_feed_configs`** — every feed is a standard feed. The personal fork can add `feed_type` via a separate migration on top of the gem's migration. This keeps the public schema clean.

---

## The Engine

`lib/mastodon_custom_feeds/engine.rb`:

```ruby
module MastodonCustomFeeds
  class Engine < ::Rails::Engine
    # Do not isolate — we add to Mastodon's shared namespace

    initializer 'mastodon_custom_feeds.migrations' do |app|
      unless app.root.to_s == root.to_s
        config.paths['db/migrate'].expanded.each do |path|
          app.config.paths['db/migrate'] << path
        end
      end
    end

    config.to_prepare do
      CustomFeeds::Sources::FollowedPosts.register!
      CustomFeeds::Sources::RemoteTagTimeline.register!
      CustomFeeds::Sources::RemotePublicTimeline.register!

      CustomFeeds::Filters::InteractedPosts.register!
      CustomFeeds::Filters::BlockedTags.register!
      CustomFeeds::Filters::FriendsLiked.register!
      CustomFeeds::Filters::FollowedAccounts.register!
      CustomFeeds::Filters::HomeFilters.register!

      CustomFeeds::RemovalStrategies::OnInteraction.register!
      CustomFeeds::RemovalStrategies::TimeBased.register!

      CustomFeeds::OverflowStrategies::OldestFirst.register!

      Api::V1::Timelines::ListController.prepend(CustomFeeds::ListControllerConcern)
      FeedInsertWorker.prepend(CustomFeeds::FeedInsertConcern)
      Favourite.include(CustomFeeds::FavouriteConcern)
      Status.include(CustomFeeds::StatusConcern)
    end
  end
end
```

The personal fork's `config/initializers/custom_feeds.rb` registers the additional algorithmic components on top of what the Engine provides.

---

## Migrations

Four migrations in `db/migrate/`:

1. `create_custom_feed_configs` — no `feed_type` column (added by personal fork separately)
2. `create_custom_feed_steps` — includes `phase` values: `source`, `filter`, `removal_strategy`, `overflow_strategy`
3. `create_custom_feed_pull_cursors`
4. `migrate_new_to_me_to_custom_feeds` — safe no-op on instances without a NTM list

Host app runs `bin/rails db:migrate`; no `railties:install:migrations` needed (gem path is used directly).

---

## Routes

In `config/routes/api.rb`, inside `namespace :v1`:

```ruby
resources :custom_feeds, only: [:index, :create, :show, :update, :destroy]
```

This is the only required change to a Mastodon Ruby file. It is documented in `MASTODON_PATCHES.md` with exact line-number context.

---

## Frontend

### JavaScript install task

```bash
bin/rails mastodon_custom_feeds:install:javascript
```

Copies everything under `gem_root/app/javascript/mastodon/` into the host app's `app/javascript/mastodon/`. Files are committed to the host app and re-copied on gem upgrades.

**What is NOT copied by the task** (stays only in personal fork):

- `algorithm_options.tsx`
- `algorithmic_filter_options.tsx`
- Any Redux state or API types for algo feeds

### Four required Mastodon JS patches (one-time, documented in `MASTODON_PATCHES.md`)

1. **`navigation_panel/index.tsx`** — add a "Custom Feeds" nav entry
2. **`ui/index.jsx`** — add route for the settings page
3. **`ui/util/async-components.js`** — export `CustomFeedsSettings` lazy component
4. **`reducers/index.ts`** — register `customFeeds` reducer

---

## gemspec

```ruby
Gem::Specification.new do |spec|
  spec.name    = 'mastodon-custom-feeds'
  spec.version = '0.1.0'
  spec.authors = ['antyppdet']
  spec.summary = 'Configurable feed pipelines for Mastodon — pull from remote servers, filter by tags, create a New To Me feed, and more'
  spec.homepage = 'https://github.com/antyppdet/mastodon-custom-feeds'
  spec.license = 'AGPL-3.0'

  spec.files = Dir['lib/**/*', 'app/**/*', 'db/**/*', 'config/**/*']
  spec.require_paths = ['lib']

  spec.add_dependency 'rails', '>= 7.2'
  spec.add_dependency 'sidekiq', '>= 7'
end
```

---

## README structure

The README is the primary user-facing document. Structure:

```
# mastodon-custom-feeds

Short paragraph: what the gem does and why you'd want it.

## What you can build

### New To Me feed
[Screenshot: the NTM feed in the Mastodon web UI]
[Screenshot: the custom feed settings form for NTM config]
Text: shows posts from people you follow that you haven't interacted with yet.
      Posts disappear when you favourite, reblog, or reply.

### Follow a tag from a remote server
[Screenshot: settings form with remote_tag_timeline source configured]
Text: subscribe to #rust, #photography, etc. from any Mastodon server.
      Replaces relay servers for tag-based discovery without subscribing
      to everything that relay broadcasts.

### Pull from a remote public timeline
[Screenshot: settings form with remote_public_timeline source]
Text: follow the local timeline of a smaller server you trust.
      Useful for finding niche communities without full server federation.

### Filter the noise
Text: apply filters on top of any source — hide posts you've already
      liked, hide posts containing blocked tags, show only posts from
      accounts you follow.

## How this compares to relay servers
Relay servers broadcast *everything* from subscribed instances to your
server's public timeline, which adds federation overhead and fills
your database with content most users will never see.

Custom feeds pull only the content matching your rules, on your schedule,
into a private Redis feed for a single user. No relay subscription needed,
no extra federated content in your database.

## Requirements
- Mastodon >= 4.3 (tested against 4.3.x and 4.4.x)
- Ruby >= 3.2
- Sidekiq >= 7

## Installation

### 1. Add the gem
\`\`\`ruby
# Gemfile
gem 'mastodon-custom-feeds', github: 'antyppdet/mastodon-custom-feeds', tag: 'v0.1.0'
\`\`\`
\`\`\`bash
bundle install
\`\`\`

### 2. Run migrations
\`\`\`bash
bin/rails db:migrate
\`\`\`

### 3. Copy frontend files
\`\`\`bash
bin/rails mastodon_custom_feeds:install:javascript
\`\`\`

### 4. Apply Mastodon source patches
See MASTODON_PATCHES.md for the exact edits — five small changes across
two Ruby files and four JavaScript files.

### 5. Rebuild the frontend
\`\`\`bash
yarn build:production
\`\`\`

## Usage
[Link to usage guide or brief inline docs]

## License
AGPL-3.0 — same as Mastodon itself.
```

Screenshots go in `docs/screenshots/` and are referenced with relative paths from README.md.

---

## Installation story (host app perspective)

```ruby
# Gemfile
gem 'mastodon-custom-feeds', github: 'antyppdet/mastodon-custom-feeds', tag: 'v0.1.0'
# or during local development:
# gem 'mastodon-custom-feeds', path: '../MastodonCustomFeeds'
```

```bash
bundle install
bin/rails db:migrate
bin/rails mastodon_custom_feeds:install:javascript
# apply 5 patches from MASTODON_PATCHES.md
yarn build:production
```

On gem upgrades: bump the tag, `bundle update mastodon-custom-feeds`, re-run the JS install task, rebuild. The five Mastodon source patches are one-time and survive gem version bumps unless Mastodon restructures its navigation/reducer.

---

## Personal fork relationship

The personal fork (`personal` branch) depends on the gem plus its own additional layer:

```
mastodon (personal fork)
  └── Gemfile: gem 'mastodon-custom-feeds', path: '../MastodonCustomFeeds'
  └── config/initializers/custom_feeds.rb
        ← registers algorithmic workers, signal workers
        ← adds feed_type migration on top of gem migration
  └── app/workers/recommendations/  ← stays in fork only
  └── app/javascript/.../algorithm_options.tsx  ← stays in fork only
```

The gem's `to_prepare` fires first, then the fork's initializer adds algorithmic registrations. This layering means the gem can be updated independently of the algorithmic work.

---

## What to delete from the Mastodon fork after gem creation

| Path                                                    | Disposition                                           |
| ------------------------------------------------------- | ----------------------------------------------------- |
| `app/lib/custom_feeds/`                                 | Move to gem (strip algo code)                         |
| `app/models/custom_feed_config.rb`                      | Move to gem                                           |
| `app/models/custom_feed_step.rb`                        | Move to gem                                           |
| `app/models/custom_feed_pull_cursor.rb`                 | Move to gem                                           |
| `app/models/custom_feeds_feed.rb`                       | Move to gem                                           |
| `app/workers/custom_feeds/`                             | Move to gem                                           |
| `app/workers/recommendations/`                          | **Keep in fork only**                                 |
| `app/controllers/api/v1/custom_feeds_controller.rb`     | Move to gem                                           |
| `app/policies/custom_feed_config_policy.rb`             | Move to gem                                           |
| `app/serializers/rest/custom_feed_config_serializer.rb` | Move to gem                                           |
| `config/initializers/custom_feeds.rb`                   | Keep in fork for algo registrations                   |
| `db/migrate/*custom_feed*`                              | Move to gem (remove `feed_type` col from gem version) |
| `spec/lib/custom_feeds/`                                | Move to gem                                           |
| `spec/workers/custom_feeds/`                            | Move to gem                                           |
| `spec/models/custom_feed*_spec.rb`                      | Move to gem                                           |
| `spec/requests/api/v1/custom_feeds_spec.rb`             | Move to gem                                           |

Frontend (copied from gem on install, committed):

- `app/javascript/mastodon/features/custom_feeds_settings/` — keep, minus algo option files
- `app/javascript/mastodon/actions/custom_feeds.ts` — keep
- `app/javascript/mastodon/reducers/custom_feeds.ts` — keep
- `app/javascript/mastodon/api/custom_feeds.ts` — keep
- `app/javascript/mastodon/api_types/custom_feeds.ts` — keep

---

## Implementation steps

1. **Create the gem repo** — local path `C:\Users\antyp\IdeaProjects\MastodonCustomFeeds`, GitHub remote `antyppdet/mastodon-custom-feeds`. Initialise with `mastodon-custom-feeds.gemspec`, `lib/mastodon_custom_feeds.rb`, `lib/mastodon_custom_feeds/engine.rb`.

2. **Move and strip Ruby files** — copy `app/lib/custom_feeds/` into gem, then:
   - Remove `Recommendations::SignalWorker` calls from `favourite_concern.rb` and `status_concern.rb`
   - Remove `enqueue_candidate`, `algo_pending_key` from `feed_manager.rb`
   - Remove `algorithmic?`, `@algorithmic` and the candidate-enqueue branch from `pipeline.rb`

3. **Move models, workers, controller, policy, serializer** — verbatim from fork.

4. **Write gem migrations** — omit `feed_type` column from `create_custom_feed_configs`. Keep pull cursor migration. Keep NTM migration (it's a safe no-op on clean installs).

5. **Move frontend files** — copy into `gem_root/app/javascript/mastodon/`, excluding `algorithm_options.tsx` and `algorithmic_filter_options.tsx`. Remove any `feed_type = 'algorithmic'` UI paths from `custom_feed_form.tsx`.

6. **Write the JS install rake task** (`lib/tasks/mastodon_custom_feeds/install.rake`).

7. **Write `MASTODON_PATCHES.md`** — exact before/after diffs for the 5 Mastodon source edits, with a version table showing which Mastodon versions the patches apply to.

8. **Write `README.md`** — per the structure above. Add screenshot placeholders pointing to `docs/screenshots/`.

9. **Point the fork at the gem** — update `Gemfile` to path: `'../MastodonCustomFeeds'`. Run `bundle install`. Delete moved files. Add back algo-only code in fork's `config/initializers/custom_feeds.rb`. Verify `db:migrate`, boot, and run tests.

10. **Take screenshots** — with the dev container running, create example feeds (NTM, remote tag, remote public) and capture screenshots for `docs/screenshots/`.

11. **Tag `v0.1.0`** once fork depends on gem cleanly and tests pass. Publish README screenshots.

---

## Open questions / deferred decisions

- **RubyGems publication**: defer until the API is stable. GitHub source (`github: '...'`) is sufficient for self-hosted instances.
- **Mastodon version targeting**: gem declares `>= 4.3` in README. `to_prepare` will raise `NameError` at boot if expected Mastodon classes are absent — that's the version mismatch signal.
- **Algorithmic feeds in v0.2**: once the gem is stable, a `mastodon-custom-feeds-algo` extension gem can add the ML layer on top, keeping the base gem dependency-free of any Python/ML tooling.
- **Compiled JS alternative**: pre-compiling frontend to a single `<script>` tag would eliminate all JS patches but requires a separate React root with no Redux store access. Out of scope.
- **Route auto-mounting**: if the one `config/routes/api.rb` line proves to be the biggest adoption barrier, v0.2 can evaluate `config.after_initialize { Rails.application.routes.draw { ... } }`.
