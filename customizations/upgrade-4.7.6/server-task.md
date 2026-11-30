# Task: upgrade production to the v4.7.6 rebuild

For Claude running on the production server (`redbeardthe.ninja`). Read
`.claude/env-production.md` first.

## What is changing

`origin/personal` was force-pushed on 2026-11-30. It used to be a fork of a
4.6.0-alpha snapshot (commit `7970eb392a`). Now it is the **v4.7.6** tag plus a
few fork commits. The previous branch is kept as `origin/backup/personal-pre-4.7.6`.

- **Ruby and Node:** Ruby 3.4.8 → **4.0.10**, Node → **24.x**.
- **Media:** ImageMagick is gone, so libvips ≥ 8.13 and FFmpeg ≥ 5.1 are required.
- **Custom feeds:** now come from the `mastodon-custom-feeds` gem (GitHub
  `RedbeardTheNinja/MastodonCustomFeeds`). The fork commits the frontend files, so
  do not run the gem's `install:javascript` task here.
- **Migrations:** 35 upstream ones. Some are long, and they are split into
  pre-deployment and post-deployment migrations.
- **Users:** anyone who hasn't signed in since before 4.3 will be logged out.
- **Settings:** no new `.env.production` settings are required.
  `DISABLE_EMAIL_SUBSCRIPTIONS` is optional.

## Rules

- Run everything as the `mastodon` user from `/home/mastodon/live`, with rbenv on the PATH:
  ```bash
  sudo -u mastodon bash -lc 'cd ~/live && export PATH="$HOME/.rbenv/shims:$HOME/.rbenv/bin:$PATH" && eval "$(rbenv init -)" && <command>'
  ```
- Steps marked **[user]** need root. Ask the user to run
  `sudo bash customizations/upgrade-4.7.6/sudo-steps.sh <subcommand>` and paste back
  the output. Never run them yourself.
- Stop and report if anything fails. Do not improvise fixes to migrations or to
  `.env.production`.
- Keep a log of every command and its result, and give it to the user at the end.

## Steps

### 0. Look before changing anything

```bash
git status --short          # must be clean; report local changes, don't discard them
git log -1 --oneline        # note the deployed commit
ruby -v; node -v
bundle config               # report any `local.*` override (there should be none)
RAILS_ENV=production bin/rails db:migrate:status | tail -15
```

1. Confirm these migrations show `up`:
   - `20260404000001` to `20260404000004`
   - `20260410000005`
   - `20260413000001`, if that column was ever added

   These versions match the new branch, so they won't run again. If any is `down`
   but its table already exists, **stop and report**.

2. Run `sudo bash customizations/upgrade-4.7.6/sudo-steps.sh check` **[user]**. The
   script lives in the new branch, so give the user its contents, or have them run it
   once step 2 has fetched the new branch.

### 1. System prerequisites and backup [user]

```bash
sudo bash customizations/upgrade-4.7.6/sudo-steps.sh prereqs   # only if check failed
sudo bash customizations/upgrade-4.7.6/sudo-steps.sh backup
```

Don't continue until the backup path has been reported.

### 2. Get the new code

```bash
git fetch origin
git checkout personal
git reset --hard origin/personal   # only after step 0 showed a clean tree
git log -1 --oneline               # expect "Update dev container guide…" or newer
```

### 3. Ruby 4.0.10

```bash
git -C ~/.rbenv/plugins/ruby-build pull     # so ruby-build knows 4.0.10
RUBY_CONFIGURE_OPTS=--with-jemalloc rbenv install -s 4.0.10
rbenv global 4.0.10                          # .ruby-version also pins it
ruby -v                                      # 4.0.10
ruby -r rbconfig -e 'puts RbConfig::CONFIG["MAINLIBS"]'   # should mention jemalloc
gem install bundler --no-document
```

### 4. Dependencies

```bash
bundle config deployment 'true'
bundle config without 'development test'
bundle install -j$(getconf _NPROCESSORS_ONLN)
corepack prepare --activate
yarn install --immutable
```

`bundle install` downloads the gem from GitHub at the commit pinned in
`Gemfile.lock`. Check that this commit is `v0.1.0` or later:

```bash
grep -A2 MastodonCustomFeeds Gemfile.lock
```

### 5. Precompile assets

```bash
RAILS_ENV=production bin/rails assets:precompile
```

The old build keeps running until the restart.

### 6. Pre-deployment migrations

```bash
SKIP_POST_DEPLOYMENT_MIGRATIONS=true RAILS_ENV=production bin/rails db:migrate
```

Some of these are long. Run them in `tmux` or under `nohup`, and don't stop them.

### 7. Restart [user]

```bash
sudo bash customizations/upgrade-4.7.6/sudo-steps.sh restart
```

Then check:

```bash
curl -fsS https://redbeardthe.ninja/health
curl -fsS https://redbeardthe.ninja/api/v2/instance | head -c 300   # look for "version":"4.7.6"
```

### 8. Post-deployment migrations, then restart again [user]

```bash
RAILS_ENV=production bin/rails db:migrate
RAILS_ENV=production bin/rails db:migrate:status | grep -c '^\s*down'   # expect 0
```

Then run `sudo-steps.sh restart` again.

### 9. nginx header (optional) [user]

```bash
sudo bash customizations/upgrade-4.7.6/sudo-steps.sh nginx
```

### 10. Check that it works

- **Logs:** `journalctl -u mastodon-web -u mastodon-sidekiq -u mastodon-streaming --since "15 min ago" | grep -iE "error|exception" | head`
- **Sidekiq schedule:** should list `custom_feeds_pull_sources`,
  `custom_feeds_time_based_removal`, `custom_feeds_stats_collector` and
  `recommendations_algorithmic_feeds`:
  ```bash
  RAILS_ENV=production bin/rails runner 'puts Sidekiq.get_schedule.keys.sort' 2>/dev/null
  ```
  If the runner prints nothing (the schedule is loaded in the Sidekiq process),
  check the Sidekiq web UI's Recurring Jobs tab instead.
- **Custom feeds:**
  ```bash
  RAILS_ENV=production bin/rails runner 'p CustomFeedConfig.group(:feed_type).count'
  ```
  Every config should have a `feed_type`: `standard` or `algorithmic`.
- **Media:** ask the user to upload an image and a short video. This exercises
  libvips and FFmpeg.
- **In the browser:** ask the user to open `/custom_feeds` and one custom feed, and
  confirm new posts arrive.

## Rollback

Only before step 6 is it safe to just switch the code back:

```bash
git checkout backup/personal-pre-4.7.6 && rbenv global 3.4.8 && bundle install && RAILS_ENV=production bin/rails assets:precompile
```

Then restart [user].

After migrations have run, restore the database from the step 1 backup
(`pg_restore -c -d mastodon_production <file>`) and restart the old code. Do this
only with the user's go-ahead.
