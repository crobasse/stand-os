#!/usr/bin/env bash
# With 2+ screens: the latest-photo window goes fullscreen on the 2nd screen.
sleep 6
mapfile -t outs < <(xrandr --query | awk '/ connected/ {print $1}')
if [ "${#outs[@]}" -ge 2 ]; then
  i3-msg "workspace 2 output ${outs[1]}" >/dev/null
  i3-msg '[title="PhotoStandLatest"] move container to workspace 2' >/dev/null
  i3-msg 'workspace 2; fullscreen enable; workspace 1' >/dev/null
fi
