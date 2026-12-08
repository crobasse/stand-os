#!/usr/bin/env bash
# Opens the frontend in a Chromium app window (wait page until the stack answers).
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}"
profile="$cache_dir/stand-chromium"
if [ "${1:-}" = "--restart" ]; then
  pkill -f -- "--user-data-dir=$profile" || true
  sleep 1
fi
mkdir -p "$profile"
# Remove stale Singleton locks left behind after a hard reboot or hostname change.
if ! pgrep -f -- "--user-data-dir=$profile" >/dev/null 2>&1; then
  rm -f "$profile/SingletonLock" "$profile/SingletonCookie" "$profile/SingletonSocket"
fi
exec chromium \
  --app=file:///etc/photostand/wait.html \
  --user-data-dir="$profile" \
  --no-first-run --no-default-browser-check --noerrdialogs \
  --disable-translate --disable-infobars --disable-session-crashed-bubble \
  --password-store=basic \
  >"$cache_dir/stand-chromium.log" 2>&1
