#!/usr/bin/env bash
# Loads the offline Docker image bundle (stand-images.tar.zst) if one is available:
#   1. photostand.bundle_url=<http url> on the kernel command line (PXE server)
#   2. <data>/offline/ or /opt/photostand-offline/
#   3. a removable disk labelled STAND-BUNDLE
# No bundle found -> exit 0 (docker compose pulls/builds online instead).
data="${DATA_DIR:-/var/lib/photostand}"
bundle=""
work="$data/offline"
mkdir -p "$work"

url="$(tr ' ' '\n' </proc/cmdline | sed -n 's/^photostand\.bundle_url=//p' | head -n1)"

if [ -f "$work/stand-images.tar.zst" ]; then
  bundle="$work/stand-images.tar.zst"
elif [ -f /opt/photostand-offline/stand-images.tar.zst ]; then
  bundle="/opt/photostand-offline/stand-images.tar.zst"
elif dev="$(blkid -L STAND-BUNDLE 2>/dev/null)" && [ -n "$dev" ]; then
  mkdir -p /run/stand-bundle
  mount -o ro "$dev" /run/stand-bundle
  [ -f /run/stand-bundle/stand-images.tar.zst ] && bundle="/run/stand-bundle/stand-images.tar.zst"
elif [ -n "$url" ]; then
  echo "[preload] downloading bundle from $url"
  if curl -fsSL --retry 3 -o "$work/stand-images.tar.zst.part" "$url"; then
    curl -fsSL -o "$work/stand-images.tar.zst.sha256" "$url.sha256" || true
    mv "$work/stand-images.tar.zst.part" "$work/stand-images.tar.zst"
    bundle="$work/stand-images.tar.zst"
  else
    echo "[preload] bundle download failed, continuing online"
    rm -f "$work/stand-images.tar.zst.part"
  fi
fi

if [ -z "$bundle" ]; then
  echo "[preload] no offline bundle found"
  exit 0
fi

sum="$(sha256sum "$bundle" | awk '{print $1}')"
if [ -f "$work/.loaded-$sum" ]; then
  echo "[preload] bundle already loaded ($sum)"
  exit 0
fi

sumfile="${bundle}.sha256"
if [ -f "$sumfile" ] && [ "$(awk '{print $1}' "$sumfile")" != "$sum" ]; then
  echo "[preload] checksum mismatch for $bundle" >&2
  exit 1
fi

echo "[preload] loading $bundle"
zstd -dc "$bundle" | docker load
touch "$work/.loaded-$sum"
