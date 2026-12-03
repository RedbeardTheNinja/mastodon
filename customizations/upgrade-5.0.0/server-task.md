# Task: upgrade production from the v4.7.6 rebuild to the v5.0.0 rebuild

For Claude running on the production server (`redbeardthe.ninja`), or for the user
following along by hand. Read `.claude/env-production.md` first.

## What is changing

`personal` moves from **v4.7.6 + fork commits** to **v5.0.0 + the same fork
commits** (built on the dev machine as branch `rebuild/v5.0.0`). The current
`personal` is kept as `backup/personal-pre-5.0.0`.

- **Ruby:** unchanged (4.0.10). **Node:** must be **24 or newer**
  (`engines: >=24`; `.nvmrc` says 26). Production had NodeSource Node 22, which
  5.0 no longer supports, so step 3 upgrades it.
- **Redis:** must be **7.2 or newer**. Ubuntu 24.04 ships 7.0, so this probably
  needs an upgrade (step 3). **PostgreSQL:** 14 or newer.
- **Migrations:** 18 pre-deployment and 2 post-deployment ones, all upstream. The
  fork adds none. Post-deployment drops `accounts.private_key`; keys have lived in
  `keypairs` since 4.7. Step 0 checks that before anything runs.
- **Custom feeds gem:** moves from `v0.1.0` (Mastodon 4.7 only) to commit `9499d90`
  on `main` (Mastodon 5.0). The fork already contains the gem's frontend files, so
  don't run `mastodon_custom_feeds:install:javascript` here.
- **Web UI:** the new 5.0 design. Lists appear as "Custom Feeds" in the sidebar.
  The gem's settings page is the "Feed Settings" link in that section.
- **Settings:** no new `.env.production` settings are required. Optional:
  `ES_API_KEY`, `DISABLE_ANNOUNCEMENT_REACTIONS`, `RACK_COMPRESS` (Cloudflare
  already compresses, so leave it off).
- **Search:** no Elasticsearch index changes, so `tootctl search deploy` isn't needed.

## Before you start (dev machine, not the server)

The server installs the gem from GitHub and the fork from `origin/personal`, so both
must be pushed first. On the dev machine:

```bash
# 1. Gem: push the 5.0 support commit (main is 1 ahead of origin/main)
git -C ../MastodonCustomFeeds push origin main

# 2. Fork: keep the current personal, then move personal to the rebuild
git push origin personal:backup/personal-pre-5.0.0
git push --force-with-lease=personal origin rebuild/v5.0.0:personal
```

Optionally tag the gem (`v0.2.0`) and pin the Gemfile to the tag afterwards. The
lock pins the commit either way.

## Rules

- Run everything as the `mastodon` user from `/home/mastodon/live`, with rbenv on the PATH:
  ```bash
  sudo -u mastodon bash -lc 'cd ~/live && export PATH="$HOME/.rbenv/shims:$HOME/.rbenv/bin:$PATH" && eval "$(rbenv init -)" && <command>'
  ```
- Steps marked **[user]** need root. Ask the user to run
  `sudo bash customizations/upgrade-5.0.0/sudo-steps.sh <subcommand>` and paste back
  the output. Never run them yourself.
- Stop and report if anything fails. Do not improvise fixes to migrations or to
  `.env.production`.
- Keep a log of every command and its result, and give it to the user at the end.

## Steps

### 0. Look before changing anything

```bash
git status --short          # expect only untracked keybert-service/venv/ and public/ media
git log -1 --oneline        # note the deployed commit (the v4.7.6 rebuild)
ruby -v; node -v            # 4.0.10; v24.x
bundle config               # report any `local.*` override (there should be none)
RAILS_ENV=production bin/rails db:migrate:status | grep -c '^\s*down'   # expect 0
```

If any migration is still `down`, the 4.7.6 upgrade didn't finish. **Stop and
report.** Zero-downtime upgrades to 5.0 are only supported from a fully migrated 4.7.

Check that every local private key has been copied to `keypairs`. The 5.0
post-deployment migration drops the old column:

```bash
psql -d mastodon_production -tAc "SELECT count(*) FROM accounts a
  WHERE a.domain IS NULL AND a.private_key IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM keypairs k WHERE k.account_id = a.id)"
```

The result must be **0**. Otherwise **stop and report**, because those accounts
would lose their signing keys.

Note the relay count, which step 7 uses:

```bash
psql -d mastodon_production -tAc "SELECT count(*) FROM relays"
```

### 1. System check [user]

The script is in the new branch. Until step 2 fetches it, give the user its
contents, or run `git show origin/personal:customizations/upgrade-5.0.0/sudo-steps.sh > /tmp/sudo-steps.sh`
after a `git fetch`.

```bash
sudo bash customizations/upgrade-5.0.0/sudo-steps.sh check
```

Expect Redis to be flagged if it is older than 7.2. Anything else marked `!!`:
**stop and report**.

### 2. Backup [user]

```bash
sudo bash customizations/upgrade-5.0.0/sudo-steps.sh backup
```

Don't continue until the backup path has been reported.

### 3. Redis 7.2+ and Node 24 [user, only if step 1 flagged them]

```bash
sudo bash customizations/upgrade-5.0.0/sudo-steps.sh redis
```

This adds Redis's apt repository (packages.redis.io) and upgrades `redis-server` in
place to the newest **7.4.x**. It also pins 7.4 in `/etc/apt/preferences.d/redis-7.4`,
so `apt upgrade` won't jump to 8.x; delete that file to allow 8. It keeps `/etc/redis/redis.conf` and backs up `/etc/redis` first. The 4.7.6
code keeps running against the new Redis, so the site stays up. Check that the
script reports a version ≥ 7.2, `PONG`, and roughly the same key count as before.
Then upgrade Node if `check` flagged it:

```bash
sudo bash customizations/upgrade-5.0.0/sudo-steps.sh node
```

The running Mastodon processes keep the Node they started with. Only the streaming
server and the asset build use Node, and both get the new one from step 5 on.
Then:

```bash
curl -fsS https://redbeardthe.ninja/health
```

### 4. Get the new code

```bash
git fetch origin
git checkout personal
git reset --hard origin/personal   # only after step 0 showed no unexpected changes
git log -1 --oneline               # expect the newest commit on origin/personal
grep -m1 -A1 MastodonCustomFeeds Gemfile.lock   # expect revision 9499d90...
```

### 5. Dependencies and assets

```bash
bundle install -j$(getconf _NPROCESSORS_ONLN)   # deployment/without config from 4.7.6 still applies
corepack prepare --activate
yarn install --immutable
RAILS_ENV=production bin/rails assets:precompile
```

If `charlock_holmes` fails to build, retry with
`BUNDLE_BUILD__CHARLOCK_HOLMES="--with-cxxflags=-std=c++17" bundle install`.
The old build keeps serving until the restart.

### 6. Pre-deployment migrations

```bash
SKIP_POST_DEPLOYMENT_MIGRATIONS=true RAILS_ENV=production bin/rails db:migrate
```

These are small table and index additions. Run them under `nohup` with a log
anyway, and don't stop them.

### 7. Restart [user]

```bash
sudo bash customizations/upgrade-5.0.0/sudo-steps.sh restart
```

5.0 needs the streaming server restarted too, and the script does that. Then:

```bash
curl -fsS https://redbeardthe.ninja/health
curl -fsS https://redbeardthe.ninja/api/v2/instance | head -c 300   # look for "version":"5.0.0"
```

### 8. Post-deployment migrations, then restart again [user]

```bash
RAILS_ENV=production bin/rails db:migrate
RAILS_ENV=production bin/rails db:migrate:status | grep -c '^\s*down'   # expect 0
```

These two migrations drop `accounts.private_key` and attach each relay to its
account. `BackfillRelaysAccountId` deletes any relay whose actor account can't be
found. Compare the relay count with the one from step 0 and report any difference.
Relay setup also changed in 5.0, so re-add a dropped relay by its fediverse handle
in Administration › Relays.

Then run `sudo-steps.sh restart` again.

### 9. nginx (optional) [user]

```bash
sudo bash customizations/upgrade-5.0.0/sudo-steps.sh nginx
```

This swaps the deprecated `listen … http2` for `http2 on;`, but only on
nginx ≥ 1.25.1. On Ubuntu's nginx 1.24 it does nothing, which is correct.

### 10. Check that it works

- **Logs:** `journalctl -u mastodon-web -u mastodon-sidekiq -u mastodon-streaming --since "15 min ago" | grep -iE "error|exception" | head`
- **Streaming:** `journalctl -u mastodon-streaming --since "15 min ago" | tail -5`
  should show it listening with no Redis errors (5.0 uses ioredis 6).
- **Sidekiq schedule:** the Recurring Jobs tab in the Sidekiq web UI should list
  `custom_feeds_pull_sources`, `custom_feeds_time_based_removal`,
  `custom_feeds_stats_collector` and `recommendations_algorithmic_feeds`.
- **Custom feeds:**
  ```bash
  RAILS_ENV=production bin/rails runner 'p CustomFeedConfig.group(:feed_type).count'
  redis-cli --scan --pattern 'feed:custom:*' | head -3
  redis-cli --scan --pattern 'feed:algo:*:pending' | head -3
  ```
- **In the browser (user):**
  - The sidebar shows Custom Feeds › Feed Settings.
  - `/custom_feeds` lists the feeds and has the signals/admin buttons and
    "Add custom feed".
  - Each custom feed timeline loads, and new posts arrive.
  - Favouriting a post in a "New To Me" style feed removes it.
  - `/custom_feeds/signals` shows signals.
- **Media:** upload an image and a short video.
- **Server Health:** open the new Administration › Server Health page and report
  any failed check.

## After the upgrade: behaviour to know about

- **Own boosts** are hidden from your home feed by default. Toggle in Preferences
  › Appearance ("Show my own boosts in my main feed"). Own posts can be hidden too.
- **Relays** are set up by fediverse handle now, with per-user opt-in controls under
  Privacy and reach.
- **API clients:** auth errors return HTTP 422 instead of 200, empty searches return
  400, and `vapid_key` is gone from the Application entity. Very old apps may notice.
- **New admin settings** worth a look: robots.txt (more AI crawlers blocked by
  default), external discovery tab, server directory opt-in, and postponing
  confirmation emails until approval.
- **Collapsed sidebar:** in the collapsed desktop sidebar, the custom feeds menu has
  no Feed Settings link. Expand the sidebar, or go to `/custom_feeds`.

## Rollback

**Before step 8**, the 5.0 pre-deployment migrations are compatible with the 4.7.6
code, so switching the code back is enough:

```bash
git checkout backup/personal-pre-5.0.0 && bundle install && yarn install --immutable && RAILS_ENV=production bin/rails assets:precompile
```

Then restart [user]. The old lock pins gem `v0.1.0`, so the 4.7 gem comes back
with it. The Redis upgrade doesn't need undoing.

**After step 8**, `accounts.private_key` is gone. Restore the database from the
step 2 backup (`pg_restore -c -d mastodon_production <file>`), then switch the code
back as above. Do this only with the user's go-ahead.
