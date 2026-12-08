#!/usr/bin/env bash
# Syncs the pinned stand-monorepo into <data>/runtime, resolves effective
# COMPOSE_PROFILES / STAND_ID, and prepares persistent state.
# Env: DATA_DIR, MONOREPO (read-only source), STAND_ID, COMPOSE_PROFILES, EFFECTIVE_ENV.
data="${DATA_DIR:?DATA_DIR is required}"
src="${MONOREPO:?MONOREPO is required}"
effective_env="${EFFECTIVE_ENV:-/run/photostand-effective.env}"
puid=1000

# Resolution order (lowest -> highest priority):
#   1. NixOS service defaults (COMPOSE_PROFILES / STAND_ID)
#   2. Persistent <data>/env/stand-os.conf (installed disk / external STAND-DATA)
#   3. Kernel cmdline (photostand.profile= / photostand.stand_id=)
#   4. Interactive live menu choice (/run/photostand-live.conf)
profile="${COMPOSE_PROFILES:-${PROFILE:-primary}}"
stand_id="${STAND_ID:-stand-a}"

load_conf() {
  local f="$1"
  [ -f "$f" ] || return 0
  local v
  v="$(awk -F= '/^(COMPOSE_PROFILES|PROFILE)=/{val=$2} END{print val}' "$f" | tr -d "\r\"'")"
  [ -n "$v" ] && profile="$v"
  v="$(awk -F= '/^STAND_ID=/{val=$2} END{print val}' "$f" | tr -d "\r\"'")"
  [ -n "$v" ] && stand_id="$v"
}

load_conf "$data/env/stand-os.conf"

if [ -r /proc/cmdline ]; then
  cmd_profile="$(tr ' ' '\n' </proc/cmdline | sed -n 's/^photostand\.profile=//p' | tail -n1)"
  cmd_id="$(tr ' ' '\n' </proc/cmdline | sed -n 's/^photostand\.stand_id=//p' | tail -n1)"
  [ -n "$cmd_profile" ] && profile="$cmd_profile"
  [ -n "$cmd_id" ] && stand_id="$cmd_id"
fi

load_conf /run/photostand-live.conf

runtime="$data/runtime"
mkdir -p "$data/env" "$data/capture" "$data/offline" "$data/drivers" "$data/watermarks" "$runtime"

# Export effective runtime variables for docker compose & tether service.
cat >"$effective_env" <<EOF
COMPOSE_PROJECT_NAME=photostand
COMPOSE_PROFILES=$profile
PROFILE=$profile
STAND_ID=$stand_id
EOF
chmod 0644 "$effective_env"

# 1. Code: replace runtime from the pinned revision, keep local state (.env, volumes).
rsync -a --delete --chmod=u+rwX,go+rX \
  --exclude=/infra/.env --exclude=/infra/volumes \
  "$src"/ "$runtime"/

# 2. Secrets: generated once, then preserved across reinstalls/updates (STAND-DATA).
if [ ! -f "$data/env/.env" ]; then
  rm -f "$runtime/infra/.env"
  bash "$runtime/infra/scripts/init-env.sh"
  sed -i \
    -e "s/^PUID=.*/PUID=$puid/" \
    -e "s/^PGID=.*/PGID=$puid/" \
    -e "s/^STAND_ID=.*/STAND_ID=$stand_id/" \
    -e "s/^COMPOSE_PROFILES=.*/COMPOSE_PROFILES=$profile/" \
    "$runtime/infra/.env"
  mv -f "$runtime/infra/.env" "$data/env/.env"
fi
chown "$puid:$puid" "$data/env/.env"
chmod 0600 "$data/env/.env"
ln -sfn "$data/env/.env" "$runtime/infra/.env"

# 3. Captures: watch/ processed/ failed/ owned by the ingest/tether user.
mkdir -p "$data/capture/$stand_id/watch" "$data/capture/$stand_id/processed" "$data/capture/$stand_id/failed"
chown -R "$puid:$puid" "$data/capture"
mkdir -p "$runtime/infra/volumes"
# init-env.sh creates $runtime/infra/volumes/capture as a real directory on first boot;
# remove it before symlinking so `ln -sfn` does not nest `capture/capture`.
if [ -d "$runtime/infra/volumes/capture" ] && [ ! -L "$runtime/infra/volumes/capture" ]; then
  rm -rf "$runtime/infra/volumes/capture"
fi
ln -sfn "$data/capture" "$runtime/infra/volumes/capture"

# 4. Optional overrides kept on the data partition (printer drivers, custom logos).
if [ -n "$(ls -A "$data/drivers" 2>/dev/null)" ]; then
  rm -rf "$runtime/infra/print-vm/drivers"
  ln -sfn "$data/drivers" "$runtime/infra/print-vm/drivers"
fi
if [ -n "$(ls -A "$data/watermarks" 2>/dev/null)" ]; then
  rm -rf "$runtime/infra/watermark"
  ln -sfn "$data/watermarks" "$runtime/infra/watermark"
fi

echo "[stand-prepare] runtime ready: $runtime (COMPOSE_PROFILES=$profile STAND_ID=$stand_id)"
