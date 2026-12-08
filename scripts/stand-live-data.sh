#!/usr/bin/env bash
# Live mode: mount an external disk labelled STAND-DATA if present, else a tmpfs.
data="${DATA_DIR:-/var/lib/photostand}"
mkdir -p "$data"
if mountpoint -q "$data"; then exit 0; fi
if dev="$(blkid -L STAND-DATA 2>/dev/null)" && [ -n "$dev" ]; then
  mount "$dev" "$data"
  echo "[live-data] persistent STAND-DATA mounted from $dev"
else
  mount -t tmpfs -o size=60%,mode=0755 tmpfs "$data"
  echo "[live-data] no STAND-DATA disk: data kept in RAM (lost at shutdown)"
fi
