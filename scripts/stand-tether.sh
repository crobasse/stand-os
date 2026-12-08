#!/usr/bin/env bash
# USB PTP tethering wrapper for Photo Stand (gphoto2).
# Applies Canon EOS session settings BEFORE --capture-tethered in the SAME gphoto2
# invocation:
#   - capturetarget=0   : stream directly from internal RAM to PC (no SD card required)
#   - disablemodedial=0 : undo libgphoto2 >= 2.5.31 SetModeDialDisable(1) BUSY lock
#   - uilock=0          : release Canon UI lock so body controls remain usable

stand_id="${STAND_ID:-stand-a}"
capture_dir="${CAPTURE_DIR:-/var/lib/photostand/capture/$stand_id}"
watch_dir="$capture_dir/watch"
staging_dir="$capture_dir/.tether-staging"
hook_script="$staging_dir/move-to-watch.sh"

mkdir -p "$watch_dir" "$staging_dir"

cat >"$hook_script" <<EOF
#!/bin/sh
set -eu
if [ "\${ACTION:-}" = "download" ] && [ -n "\${ARGUMENT:-}" ] && [ -f "\$ARGUMENT" ]; then
  base="\$(basename -- "\$ARGUMENT")"
  mv -f -- "\$ARGUMENT" "$watch_dir/\$base"
  echo "[tether] Transféré vers watch/ : \$base"
fi
EOF
chmod 0755 "$hook_script"

echo "[tether] Détection des appareils USB PTP (gphoto2 --auto-detect) :"
gphoto2 --auto-detect

extra_args=()
cfg_list="$(gphoto2 --list-config 2>/dev/null || true)"
if [ -n "$cfg_list" ]; then
  if grep -qE '/capturetarget$' <<<"$cfg_list"; then
    extra_args+=(--set-config capturetarget=0)
  fi
  if grep -qE '/disablemodedial$' <<<"$cfg_list"; then
    extra_args+=(--set-config disablemodedial=0)
  fi
  if grep -qE '/uilock$' <<<"$cfg_list"; then
    extra_args+=(--set-config uilock=0)
  fi
  sleep 0.5
fi

echo "[tether] Écoute USB active -> $watch_dir (options : ${extra_args[*]:-aucune})"

# gphoto2 creates a temporary file (tmpfileXXXXXX) in the current working directory
# before renaming to --filename; systemd defaults cwd to '/' (unwritable for 'stand').
cd "$staging_dir"
export TMPDIR="$staging_dir"

exec gphoto2 \
  "${extra_args[@]}" \
  --filename "$staging_dir/%Y%m%d_%H%M%S_%f.%C" \
  --hook-script "$hook_script" \
  --capture-tethered
