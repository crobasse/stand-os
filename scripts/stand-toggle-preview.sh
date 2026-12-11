#!/usr/bin/env bash
# Toggles (or explicitly shows/hides) the PhotoStandLatest HQ preview window.
# - On 1 screen : starts/stops feh fullscreen on workspace 2 and switches between
#                 workspace 2 (preview) and workspace 1 (frontend).
# - On 2+ screens: temporarily hides/restores the preview on screen 2 until the
#                 next toggle or monitor hotplug.
# Usage: stand-toggle-preview [toggle|show|hide]

action="${1:-toggle}"
latest="${LATEST_FILE:-/run/photostand/latest.jpg}"
state_dir="${XDG_RUNTIME_DIR:-/tmp}"
manual_flag="$state_dir/stand-preview-manual"
hidden_flag="$state_dir/stand-preview-hidden"

is_preview_running() {
  pgrep -f -- '--title PhotoStandLatest' >/dev/null 2>&1
}

connected_outputs() {
  local out
  out="$(xrandr --query 2>/dev/null || true)"
  awk '/ connected/ {c++} END {print c+0}' <<<"$out"
}

show_preview() {
  local count="$1"
  [ -f "$latest" ] || exit 0

  rm -f "$hidden_flag"
  if [ "$count" -lt 2 ]; then
    touch "$manual_flag"
  fi

  if ! is_preview_running; then
    feh --reload 1 --scale-down --auto-zoom --borderless --title PhotoStandLatest -B black "$latest" </dev/null >/dev/null 2>&1 &
  fi

  if [ "$count" -lt 2 ]; then
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
      if i3-msg -t get_tree 2>/dev/null | grep -q '"PhotoStandLatest"'; then
        i3-msg '[class="feh" title="PhotoStandLatest"] move container to workspace number 2; workspace number 2; [class="feh" title="PhotoStandLatest"] fullscreen enable' >/dev/null 2>&1 || true
        return 0
      fi
      sleep 0.2
    done
  fi
}

hide_preview() {
  local count="$1"

  rm -f "$manual_flag"
  if [ "$count" -ge 2 ]; then
    touch "$hidden_flag"
  else
    rm -f "$hidden_flag"
  fi

  if is_preview_running; then
    pkill -f -- '--title PhotoStandLatest' || true
  fi

  if [ "$count" -lt 2 ]; then
    i3-msg 'workspace number 1' >/dev/null 2>&1 || true
  fi
}

count="$(connected_outputs)"

case "$action" in
  show)
    show_preview "$count"
    ;;
  hide)
    hide_preview "$count"
    ;;
  toggle)
    if is_preview_running; then
      hide_preview "$count"
    else
      show_preview "$count"
    fi
    ;;
  *)
    echo "Usage: stand-toggle-preview [toggle|show|hide]" >&2
    exit 2
    ;;
esac
