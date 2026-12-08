#!/usr/bin/env bash
# Builds stand-images.tar.zst (+ .sha256): every Docker image of the stand, for 100 % offline use.
# Usage: scripts/build-offline-bundle.sh [MONOREPO_DIR] [OUTPUT_DIR]
set -euo pipefail

here="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
monorepo="${1:-${MONOREPO:-$here/../stand-monorepo}}"
out="${2:-$here/offline}"
compose="$monorepo/infra/docker-compose.yml"

[ -f "$compose" ] || { echo "docker-compose.yml introuvable : $compose" >&2; exit 1; }
mkdir -p "$out"

# Build-only env: real secrets are generated on the stand itself.
envfile="$(mktemp)"
trap 'rm -f "$envfile"' EXIT
{
  cat "$monorepo/infra/.env.example"
  printf 'S3_SECRET_KEY=build-only\nPOSTGRES_PASSWORD=build-only\nRABBITMQ_PASS=build-only\n'
} >"$envfile"

compose_cmd=(docker compose --env-file "$envfile" -f "$compose" --profile primary --profile secondary)

echo "[bundle] pull des images tierces"
"${compose_cmd[@]}" pull --ignore-buildable
echo "[bundle] build des images du stand"
"${compose_cmd[@]}" build

mapfile -t images < <("${compose_cmd[@]}" config --images | sort -u)
echo "[bundle] ${#images[@]} images :"
printf '  %s\n' "${images[@]}"

docker save "${images[@]}" | zstd -T0 -10 -o "$out/stand-images.tar.zst" -f
(cd "$out" && sha256sum stand-images.tar.zst >stand-images.tar.zst.sha256)
echo "[bundle] OK -> $out/stand-images.tar.zst"
