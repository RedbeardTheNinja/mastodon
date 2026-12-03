# Customizations

Server-specific features and modifications built on top of the Mastodon source code for redbeardthe.ninja. Each entry below links to a document describing the feature, the files it touches, and relevant design decisions.

## Features

| Feature                                | Description                                                                                                                                                                                                                                                                                                                            |
| -------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [Custom Feeds System](custom-feeds.md) | Extensible pluggable-pipeline system for custom algorithmic feeds backed by any Mastodon List. Includes push and pull sources, multiple filter types, removal strategies, overflow strategies, and algorithmic feeds (affinity scoring with signal collection, pending queue, pluggable algorithm interface, and score-aware filters). |
| [Monitoring](monitoring.md)            | Prometheus/Grafana stack measuring custom feed performance. Documents the repo customizations that enable it (custom metrics client, StatsCollectorWorker, TypeCollector) and how to run the local stack and production exporters.                                                                                                     |
| [Plugin Plan](plugin-plan.md)          | Plan for extracting Custom Feeds into a standalone Rails Engine gem (`mastodon-custom-feeds`)                                                                                                                                                                                                                                          |

---

## Unclassified Customizations

Changes that do not belong to a specific named feature — configuration, tooling, documentation, and minor patches.

### Claude Code configuration (`.claude/`)

AI assistant context files checked into the repo so Claude Code has accurate environment knowledge across sessions.

| File                           | Purpose                                                                                                                                                                       |
| ------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `CLAUDE.md`                    | Root project instructions: stack overview, command reference, architecture notes, key conventions (constant resolution, reblog normalisation, etc.)                           |
| `.claude/env-dev-container.md` | Environment guide for the Windows/Docker dev container (`devcontainer-app-1`). Describes how to run commands, apply migrations, restart services, and deploy.                 |
| `.claude/env-production.md`    | Environment guide for the production server (`redbeardthe.ninja`). Covers rbenv Ruby, systemd service management, deploy commands, and default `sudo -u mastodon` convention. |
| `.claude/settings.local.json`  | Local Claude Code settings (tool permissions, hooks). Not committed on main — present only on `personal`.                                                                     |

### Rubocop overrides (`.rubocop.yml`)

Added `db/schema.rb` and `db/migrate/**/*` to the `AllCops` exclusion list so the auto-annotator and generated migration files do not trigger lint failures.

### Timeline architecture explainer (`timeline_explainer.md`)

Root-level reference document tracing the full journey of a remote post from ActivityPub ingestion through fan-out into Redis home-feed sorted sets. Written as a codebase orientation aid; not user-facing.

### Custom Feeds UI wiring

The settings UI ships in the `mastodon-custom-feeds` gem. Mastodon source is patched
only where the gem cannot hook in from outside; see the gem's `MASTODON_PATCHES.md`
(anchors for Mastodon 5.0):

| File                                                           | Change                                                                                                   |
| -------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| `Gemfile`                                                      | Adds the gem                                                                                             |
| `app/javascript/mastodon/features/navigation_panel/index.tsx`  | "Feed Settings" link inside upstream's Custom Feeds (lists) section                                      |
| `app/javascript/mastodon/features/ui/util/async-components.ts` | `CustomFeedsSettings` and fork-only `CustomFeedsSignals` async imports                                   |
| `app/javascript/mastodon/features/ui/index.jsx`                | `/custom_feeds` and `/custom_feeds/signals` routes                                                       |
| `app/javascript/mastodon/reducers/index.ts`                    | `customFeeds` reducer                                                                                    |
| `app/javascript/mastodon/actions/streaming.js`                 | `feeds.remove` streaming event: removes a status from one list timeline only, via `timelineDeleteStatus` |
| `app/javascript/mastodon/locales/en.json`                      | Extracted strings (`yarn i18n:extract`)                                                                  |

## Upgrade runbooks

| Runbook                                                      | Upgrade                                             |
| ------------------------------------------------------------ | --------------------------------------------------- |
| [upgrade-4.7.6/server-task.md](upgrade-4.7.6/server-task.md) | 4.6.0-alpha fork → v4.7.6 rebuild (done 2026-11-30) |
| [upgrade-5.0.0/server-task.md](upgrade-5.0.0/server-task.md) | v4.7.6 rebuild → v5.0.0 rebuild                     |

### Development seed task (`lib/tasks/dev.rake` — `dev:seed_custom_feeds`)

Replaces the old `dev:setup_new_to_me` task. Seeds two custom feeds for the admin account:

- **New To Me** (standard feed) — `followed_posts` source, `interacted_posts` filter, `on_interaction` removal. 4 test posts pushed directly into Redis.
- **Algorithm Test** (algorithmic feed) — `followed_posts` source routed to pending queue, `affinity_score` algorithm, `min_signals: 2`, `min_score: 5.0`. Pre-seeds `tag:algorithmtest` and `account:algo_poster` signals with weight 6.0 each (simulating 3 reblogs). Two posts tagged `#algorithmtest` score ~12.0 and are promoted; two posts from an unknown author score ~0.0 and are filtered out. Set `ALGO_FEED_RUN_WORKER=1` to run the algorithm worker inline and print promoted vs expected IDs. Safe to run multiple times.

### NSFW feed seed task (`lib/tasks/custom_feeds_seed.rake` — `custom_feeds:seed_nsfw`)

One-shot task that creates an NSFW custom feed on the admin account backed by `remote_tag_timeline` sources pulling `#nsfw` from `mastodon.social` and `mastodon.art`. Intended for initial server setup.
