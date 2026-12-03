#!/usr/bin/env bash
# Root-only steps for upgrading redbeardthe.ninja from the v4.7.6 rebuild to the
# v5.0.0 rebuild of `personal`. Everything else runs as the mastodon user; see
# server-task.md for the full order.
#
# Usage (as a sudoer):
#   sudo bash sudo-steps.sh check     # read-only: versions Mastodon 5.0 needs, disk, services
#   sudo bash sudo-steps.sh redis     # upgrade Redis to >= 7.2 from packages.redis.io (only if check says so)
#   sudo bash sudo-steps.sh node      # upgrade Node to 24.x from NodeSource (only if check says so)
#   sudo bash sudo-steps.sh backup    # pg_dump + redis snapshot + .env copy
#   sudo bash sudo-steps.sh restart   # restart web, sidekiq, streaming and show status
#   sudo bash sudo-steps.sh nginx     # optional: `http2 on;` instead of `listen ... http2` (nginx >= 1.25.1 only)
set -euo pipefail

MASTODON_HOME=/home/mastodon
LIVE=$MASTODON_HOME/live
BACKUP_DIR=$MASTODON_HOME/backups
DB=mastodon_production
SERVICES=(mastodon-web mastodon-sidekiq mastodon-streaming)

need_root() { [[ $EUID -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }; }

version_ge() { [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" == "$2" ]]; }

redis_version() { redis-cli INFO server 2>/dev/null | grep -oP '^redis_version:\K[0-9.]+' || true; }

check() {
  echo "== OS";        . /etc/os-release; echo "$PRETTY_NAME"
  echo "== Disk";      df -h / "$MASTODON_HOME" | sort -u
  echo "== Services";  systemctl is-active "${SERVICES[@]}" || true

  local redis pg node vips ff nginx_v
  redis=$(redis_version)
  pg=$(sudo -u mastodon psql -d "$DB" -tAc 'SHOW server_version' 2>/dev/null | grep -oE '^[0-9]+(\.[0-9]+)?' || true)
  node=$(command node -v 2>/dev/null | tr -d v || true)
  vips=$(vips --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)
  ff=$(ffmpeg -version 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1 || true)
  nginx_v=$(command nginx -v 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' || true)
  echo "== redis     ${redis:-missing}  (need >= 7.2)"
  echo "== postgres  ${pg:-unknown}  (need >= 14)"
  echo "== node      ${node:-missing}  (need >= 24)"
  echo "== libvips   ${vips:-missing}  (need >= 8.13)"
  echo "== ffmpeg    ${ff:-missing}  (need >= 5.1)"
  echo "== ruby      $(sudo -u mastodon bash -lc 'cd ~/live && export PATH="$HOME/.rbenv/shims:$HOME/.rbenv/bin:$PATH" && ruby -v' 2>/dev/null || echo unknown)  (need 4.0.10)"
  echo "== nginx     ${nginx_v:-unknown}  (http2 directive change needs >= 1.25.1)"
  if curl -fsS -m 3 http://127.0.0.1:9200 >/dev/null 2>&1; then
    echo "== elasticsearch $(curl -fsS -m 3 http://127.0.0.1:9200 | grep -oP '"number"\s*:\s*"\K[^"]+')  (need 7.x)"
  fi

  local ok=1
  [[ -n $redis ]] && version_ge "$redis" 7.2 || { echo "!! Redis older than 7.2: run 'sudo bash $0 redis' after the backup"; ok=0; }
  [[ -n $pg ]] && version_ge "$pg" 14 || { echo "!! PostgreSQL older than 14 (or unreadable)"; ok=0; }
  [[ -n $node ]] && version_ge "$node" 24 || { echo "!! Node older than 24: run 'sudo bash $0 node'"; ok=0; }
  [[ -n $vips ]] && version_ge "$vips" 8.13 || { echo "!! libvips too old or missing"; ok=0; }
  [[ -n $ff ]] && version_ge "$ff" 5.1 || { echo "!! ffmpeg too old or missing"; ok=0; }
  (( ok )) && echo "System prerequisites OK" || echo "Fix the items marked !! before step 4 of server-task.md"
}

# Ubuntu 24.04 ships Redis 7.0; Mastodon 5.0 needs 7.2+. Install from Redis's own apt
# repository, keeping the existing /etc/redis/redis.conf. Run `backup` first.
redis() {
  need_root
  local before; before=$(redis_version)
  if [[ -n $before ]] && version_ge "$before" 7.2; then
    echo "Redis $before already satisfies >= 7.2; nothing to do"; return
  fi
  . /etc/os-release
  cp -a /etc/redis "/etc/redis.bak-pre-5.0.0-$(date +%Y%m%d-%H%M%S)"
  redis-cli SAVE >/dev/null   # flush a fresh RDB to disk before swapping binaries

  apt-get install -y lsb-release curl gpg
  curl -fsSL https://packages.redis.io/gpg | gpg --dearmor --yes -o /usr/share/keyrings/redis-archive-keyring.gpg
  chmod 644 /usr/share/keyrings/redis-archive-keyring.gpg
  echo "deb [signed-by=/usr/share/keyrings/redis-archive-keyring.gpg] https://packages.redis.io/deb $(lsb_release -cs) main" \
    > /etc/apt/sources.list.d/redis.list
  apt-get update

  # Stay on the newest 7.4.x (meets 5.0's >= 7.2, smallest step from 7.0) rather than
  # jumping to 8.x, and pin it so a later `apt upgrade` doesn't move to 8.
  # Capture the list first: piping apt-cache into head would SIGPIPE under pipefail.
  local madison target
  madison=$(apt-cache madison redis-server)
  target=$(awk '$3 ~ /^6:7\.4\./ { print $3; exit }' <<< "$madison")
  [[ -n $target ]] || { echo "No 7.4.x redis-server in packages.redis.io; stopping" >&2; exit 1; }
  echo "Installing redis-server/redis-tools $target"
  cat > /etc/apt/preferences.d/redis-7.4 <<PIN
Package: redis redis-server redis-tools redis-sentinel
Pin: version 6:7.4.*
Pin-Priority: 1001
PIN
  # Keep the local redis.conf (requirepass, bind, persistence settings) instead of the package's.
  apt-get install -y -o Dpkg::Options::=--force-confold \
    "redis-server=$target" "redis-tools=$target"
  systemctl restart redis-server
  sleep 2
  echo "Redis $before -> $(redis_version)"
  redis-cli PING
  echo "Keys in db0: $(redis-cli DBSIZE)"
}

# Mastodon 5.0 drops Node 22. Node comes from NodeSource here, so move its repo to 24.x.
node() {
  need_root
  local before; before=$(command node -v 2>/dev/null || echo none)
  if [[ $before =~ ^v([0-9]+) ]] && (( BASH_REMATCH[1] >= 24 )); then
    echo "Node $before already satisfies >= 24; nothing to do"; return
  fi
  curl -fsSL https://deb.nodesource.com/setup_24.x -o /tmp/nodesource_setup.sh
  bash /tmp/nodesource_setup.sh
  apt-get install -y nodejs
  corepack enable
  echo "Node $before -> $(command node -v)"
}

backup() {
  need_root
  local stamp dir
  stamp=$(date +%Y%m%d-%H%M%S)
  dir=$BACKUP_DIR/pre-5.0.0-$stamp
  install -d -o mastodon -g mastodon "$dir"
  echo "== pg_dump $DB -> $dir/$DB.dump"
  sudo -u mastodon pg_dump -Fc "$DB" -f "$dir/$DB.dump"
  echo "== redis snapshot"
  local rdb_dir rdb_file
  rdb_dir=$(redis-cli CONFIG GET dir | tail -1)
  rdb_file=$(redis-cli CONFIG GET dbfilename | tail -1)
  local before; before=$(redis-cli LASTSAVE)
  redis-cli BGSAVE >/dev/null
  for _ in $(seq 1 60); do [[ $(redis-cli LASTSAVE) != "$before" ]] && break; sleep 2; done
  cp "$rdb_dir/$rdb_file" "$dir/redis.rdb"
  cp "$LIVE/.env.production" "$dir/env.production"
  sudo -u mastodon git -C "$LIVE" rev-parse HEAD > "$dir/git-head.txt"
  chown -R mastodon:mastodon "$dir"; chmod 700 "$dir"
  ls -lh "$dir"
  echo "Backup done: $dir"
}

restart() {
  need_root
  systemctl daemon-reload
  # 5.0 requires a streaming server restart as well as web and sidekiq.
  systemctl restart "${SERVICES[@]}"
  sleep 5
  systemctl --no-pager --lines=5 status "${SERVICES[@]}" || true
  curl -fsS -o /dev/null -w 'local /health -> %{http_code}\n' http://127.0.0.1:3000/health || true
}

# Upstream 5.0's dist/nginx.conf replaces the deprecated `listen 443 ssl http2;` with
# `listen 443 ssl;` + `http2 on;`. The new directive only exists in nginx >= 1.25.1
# (Ubuntu 24.04 ships 1.24), so this is skipped on older nginx. Purely cosmetic.
nginx() {
  need_root
  local v conf
  v=$(command nginx -v 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' || true)
  if [[ -z $v ]] || ! version_ge "$v" 1.25.1; then
    echo "nginx ${v:-unknown} < 1.25.1: keep 'listen ... http2'. Nothing to do."; return
  fi
  conf=$(grep -lr "proxy_pass http://streaming" /etc/nginx/sites-enabled/ 2>/dev/null | head -1 || true)
  [[ -n $conf ]] || { echo "No Mastodon nginx site found in /etc/nginx/sites-enabled"; exit 1; }
  if ! grep -qE 'listen .*443 ssl http2;' "$conf"; then
    echo "$conf has no 'listen ... ssl http2' lines; nothing to do"; return
  fi
  cp "$conf" "$conf.bak-pre-5.0.0"
  sed -i -E 's/^(\s*)listen (\[::\]:)?443 ssl http2;/\1listen \2443 ssl;/' "$conf"
  # Add `http2 on;` once per server block that listens on 443.
  sed -i -E '0,/^(\s*)listen 443 ssl;/s//\1listen 443 ssl;\n\1http2 on;/' "$conf"
  command nginx -t && systemctl reload nginx
  echo "Updated $conf (backup at $conf.bak-pre-5.0.0)"
}

case "${1:-}" in
  check) check ;;
  redis) redis ;;
  node) node ;;
  backup) backup ;;
  restart) restart ;;
  nginx) nginx ;;
  *) sed -n '2,13p' "$0"; exit 1 ;;
esac
