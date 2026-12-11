#!/usr/bin/env bash
# Mirrors the newest full-resolution photo (watermarked, from the JobSvc API) to $LATEST_FILE via atomic rename.
latest="${LATEST_FILE:-/run/photostand/latest.jpg}"
api="${API_URL:-http://localhost/api/photos?limit=1&quality=full}"
interval="${POLL_SECONDS:-2}"
last_key=""

mkdir -p "$(dirname "$latest")"

write_placeholder() {
  local tmp="$latest.tmp.jpg"
  local font_args=()
  if [ -n "${PLACEHOLDER_FONT:-}" ] && [ -f "$PLACEHOLDER_FONT" ]; then
    font_args=(-font "$PLACEHOLDER_FONT")
  fi
  magick -size 1280x720 xc:'#111111' "${font_args[@]}" -gravity center -fill white -pointsize 44 \
    -annotate 0 "Photo Stand Éphémère\nEn attente de la prochaine photo…" "$tmp" 2>/dev/null \
    || magick -size 1280x720 xc:'#111111' "$tmp"
  mv -f "$tmp" "$latest"
}

if [ ! -f "$latest" ]; then
  write_placeholder
fi

while true; do
  if json="$(curl -fsS --max-time 5 "$api" 2>/dev/null)"; then
    total="$(jq -r '.total // -1' <<<"$json")"
    key="$(jq -r '.photos[0].key // empty' <<<"$json")"
    url="$(jq -r '.photos[0].url // empty' <<<"$json")"
    if [ "$total" = "0" ] && [ -n "$last_key" ]; then
      write_placeholder
      last_key=""
      echo "[latest-photo] bucket empty, restored placeholder"
    elif [ -n "$key" ] && [ -n "$url" ] && [ "$key" != "$last_key" ]; then
      tmp="$latest.tmp.jpg"
      if curl -fsS --max-time 30 -o "$tmp" "$url" && [ -s "$tmp" ]; then
        mv -f "$tmp" "$latest"
        last_key="$key"
        echo "[latest-photo] now showing $key"
      else
        rm -f "$tmp"
      fi
    fi
  fi
  sleep "$interval"
done
