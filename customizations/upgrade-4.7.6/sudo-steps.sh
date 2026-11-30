#!/usr/bin/env bash
# Root-only steps for upgrading redbeardthe.ninja to the v4.7.6 rebuild of `personal`.
# Everything else runs as the mastodon user; see server-task.md for the full order.
#
# Usage (as a sudoer):
#   sudo bash sudo-steps.sh check     # read-only: OS, packages, versions, disk
#   sudo bash sudo-steps.sh prereqs   # apt: libvips, ffmpeg, Ruby 4 build deps, Node 24
#   sudo bash sudo-steps.sh backup    # pg_dump + redis snapshot + .env copy
#   sudo bash sudo-steps.sh restart   # restart web, sidekiq, streaming and show status
#   sudo bash sudo-steps.sh nginx     # add `Forwarded ""` header (4.7 dist/nginx.conf change)
set -euo pipefail

MASTODON_HOME=/home/mastodon
LIVE=$MASTODON_HOME/live
BACKUP_DIR=$MASTODON_HOME/backups
DB=mastodon_production
SERVICES=(mastodon-web mastodon-sidekiq mastodon-streaming)

need_root() { [[ $EUID -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }; }

version_ge() { [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" == "$2" ]]; }

check() {
  echo "== OS";        . /etc/os-release; echo "$PRETTY_NAME"
  echo "== Disk";      df -h / "$MASTODON_HOME" | sort -u
  echo "== Services";  systemctl is-active "${SERVICES[@]}" || true

  local vips ff node
  vips=$(vips --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)
  ff=$(ffmpeg -version 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1 || true)
  node=$(node -v 2>/dev/null | tr -d v || true)
  echo "== libvips  ${vips:-missing}  (need >= 8.13)"
  echo "== ffmpeg   ${ff:-missing}  (need >= 5.1)"
  echo "== node     ${node:-missing}  (need 24.x for v4.7.6; >= 22 minimum)"
  echo "== ruby     $(sudo -u mastodon bash -lc 'cd ~/live && ruby -v' 2>/dev/null || echo unknown)"
  echo "== rbenv 4.0.10 installed? $(sudo -u mastodon bash -lc 'rbenv versions --bare 2>/dev/null | grep -qx 4.0.10 && echo yes || echo no')"

  local ok=1
  [[ -n $vips ]] && version_ge "$vips" 8.13 || { echo "!! libvips too old or missing"; ok=0; }
  [[ -n $ff ]] && version_ge "$ff" 5.1 || { echo "!! ffmpeg too old or missing"; ok=0; }
  [[ -n $node ]] && version_ge "$node" 22 || { echo "!! node too old or missing"; ok=0; }
  (( ok )) && echo "System prerequisites OK" || echo "Run: sudo bash $0 prereqs"
}

prereqs() {
  need_root
  . /etc/os-release
  case "$ID-$VERSION_ID" in
    ubuntu-22.04|debian-11)
      echo "$PRETTY_NAME ships ffmpeg < 5.1 and libvips < 8.13, which Mastodon 4.6+ rejects."
      echo "Upgrade the OS (Ubuntu 24.04 / Debian 12) first, or install both from backports/PPAs yourself."
      exit 1 ;;
  esac

  apt-get update
  # libvips replaces ImageMagick (4.6). libvips-tools pulls the right libvips42/42t64 package.
  # The rest are Ruby 4.0 build deps for `rbenv install` (jemalloc, yaml, ffi, ssl...).
  apt-get install -y libvips-tools ffmpeg \
    build-essential autoconf bison libssl-dev libyaml-dev libreadline-dev zlib1g-dev \
    libffi-dev libgdbm-dev libjemalloc-dev libgmp-dev rustc

  local node_major
  node_major=$(node -v 2>/dev/null | sed -E 's/^v([0-9]+).*/\1/' || echo 0)
  if (( node_major < 24 )); then
    echo "== Installing Node 24 from NodeSource"
    curl -fsSL https://deb.nodesource.com/setup_24.x -o /tmp/nodesource_setup.sh
    bash /tmp/nodesource_setup.sh
    apt-get install -y nodejs
  fi
  corepack enable
  check
}

backup() {
  need_root
  local stamp dir
  stamp=$(date +%Y%m%d-%H%M%S)
  dir=$BACKUP_DIR/pre-4.7.6-$stamp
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
  systemctl restart "${SERVICES[@]}"
  sleep 5
  systemctl --no-pager --lines=5 status "${SERVICES[@]}" || true
  curl -fsS -o /dev/null -w 'local /health -> %{http_code}\n' http://127.0.0.1:3000/health || true
}

nginx() {
  need_root
  local conf
  conf=$(grep -lr "proxy_pass http://streaming" /etc/nginx/sites-enabled/ 2>/dev/null | head -1 || true)
  [[ -n $conf ]] || { echo "No Mastodon nginx site found in /etc/nginx/sites-enabled"; exit 1; }
  if grep -q 'proxy_set_header Forwarded ""' "$conf"; then
    echo "$conf already has the Forwarded header"; return
  fi
  cp "$conf" "$conf.bak-pre-4.7.6"
  # Upstream 4.7 adds this before every `proxy_set_header Proxy "";` (web and streaming).
  sed -i 's/^\(\s*\)proxy_set_header Proxy "";/\1proxy_set_header Forwarded "";\n\1proxy_set_header Proxy "";/' "$conf"
  nginx -t && systemctl reload nginx
  echo "Updated $conf (backup at $conf.bak-pre-4.7.6)"
}

case "${1:-}" in
  check) check ;;
  prereqs) prereqs ;;
  backup) backup ;;
  restart) restart ;;
  nginx) nginx ;;
  *) sed -n '2,12p' "$0"; exit 1 ;;
esac
