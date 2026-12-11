#!/usr/bin/env bash
# Manages single vs dual-screen layout (supports hotplug and manual preview toggle):
# - 1 screen  : frontend on workspace 1 (preview hidden by default, toggleable via
#               stand-toggle-preview / Mod+Shift+p)
# - 2+ screens: frontend on screen 1 (workspace 1), HQ latest photo preview
#               fullscreen on screen 2 (workspace 2)

latest="${LATEST_FILE:-/run/photostand/latest.jpg}"
state_dir="${XDG_RUNTIME_DIR:-/tmp}"
manual_flag="$state_dir/stand-preview-manual"
hidden_flag="$state_dir/stand-preview-hidden"
prev_state=""
preview_placed=0

is_preview_running() {
  pgrep -f -- '--title PhotoStandLatest' >/dev/null 2>&1
}

stop_preview() {
  if is_preview_running; then
    pkill -f -- '--title PhotoStandLatest' || true
  fi
  preview_placed=0
}

start_preview() {
  if ! is_preview_running && [ -f "$latest" ]; then
    feh --reload 1 --scale-down --auto-zoom --borderless --title PhotoStandLatest -B black "$latest" </dev/null >/dev/null 2>&1 &
    preview_placed=0
  fi
}

place_windows() {
  local primary_out="$1"
  local secondary_out="$2"

  i3-msg '[instance="etc_photostand_wait.html"] move container to workspace number 1' >/dev/null 2>&1 || true
  i3-msg "workspace number 1; move workspace to output $primary_out" >/dev/null 2>&1 || true

  # Wait briefly for feh to actually appear in the i3 tree before moving workspace 2
  # (i3 destroys an empty workspace if we switch back to workspace 1 before feh maps,
  # and criteria commands return success:true even when 0 windows match).
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    if i3-msg -t get_tree 2>/dev/null | grep -q '"PhotoStandLatest"'; then
      i3-msg '[class="feh" title="PhotoStandLatest"] move container to workspace number 2' >/dev/null 2>&1 || true
      i3-msg "workspace number 2; move workspace to output $secondary_out; [class=\"feh\" title=\"PhotoStandLatest\"] fullscreen enable; workspace number 1" >/dev/null 2>&1 || true
      preview_placed=1
      return 0
    fi
    sleep 0.5
  done
  return 1
}

# Let i3 and Chromium finish initializing on session startup.
sleep 2

while true; do
  xrandr_out="$(xrandr --query 2>/dev/null || true)"
  mapfile -t outs < <(awk '/ connected/ {print $1}' <<<"$xrandr_out")
  state="${outs[*]}"

  if [ "${#outs[@]}" -ge 2 ]; then
    primary_out="$(awk '/ connected primary/ {print $1; exit}' <<<"$xrandr_out")"
    if [ -z "$primary_out" ]; then
      primary_out="${outs[0]}"
    fi

    secondary_out=""
    for o in "${outs[@]}"; do
      if [ "$o" != "$primary_out" ]; then
        secondary_out="$o"
        break
      fi
    done

    if [ -n "$secondary_out" ]; then
      if [ "$state" != "$prev_state" ]; then
        rm -f "$manual_flag" "$hidden_flag"
        xrandr --output "$primary_out" --auto --primary --output "$secondary_out" --auto --right-of "$primary_out" || true
        sleep 1
        prev_state="$state"
        preview_placed=0
      fi

      if [ -f "$hidden_flag" ]; then
        stop_preview
      else
        if ! is_preview_running; then
          preview_placed=0
        fi
        start_preview

        if [ "$preview_placed" -eq 0 ] && is_preview_running; then
          place_windows "$primary_out" "$secondary_out" || true
        fi
      fi
    fi
  else
    if [ "$state" != "$prev_state" ]; then
      rm -f "$manual_flag" "$hidden_flag"
      xrandr --auto || true
      prev_state="$state"
      stop_preview
      i3-msg 'workspace number 1' >/dev/null 2>&1 || true
    elif [ -f "$manual_flag" ]; then
      # User toggled preview ON manually on 1 screen; clean up stale flag if they closed feh (e.g. with q)
      if ! is_preview_running; then
        rm -f "$manual_flag"
      fi
    else
      stop_preview
    fi
  fi

  sleep 3
done
