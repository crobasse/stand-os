#!/usr/bin/env bash
# Opens the frontend in a Chromium app window (wait page until the stack answers).
profile="${XDG_CACHE_HOME:-$HOME/.cache}/stand-chromium"
if [ "${1:-}" = "--restart" ]; then
  pkill -f -- "--user-data-dir=$profile" || true
  sleep 1
fi
exec chromium \
  --app=file:///etc/photostand/wait.html \
  --user-data-dir="$profile" \
  --no-first-run --no-default-browser-check --noerrdialogs \
  --disable-translate --disable-infobars --disable-session-crashed-bubble \
  --password-store=basic
