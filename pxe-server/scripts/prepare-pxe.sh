#!/usr/bin/env bash
# Builds the PXE artefacts (netboot kernel/initrd, iPXE binaries, rendered configs) and starts the PXE stack.
# Usage: PXE_SERVER_IP=192.168.1.10 [PXE_DHCP_MODE=proxy|standalone] [PXE_DHCP_RANGE=192.168.1.100,192.168.1.200,12h]
#        pxe-server/scripts/prepare-pxe.sh [--no-start] [--bundle path/to/stand-images.tar.zst]
set -euo pipefail

here="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"
repo="$(CDPATH='' cd -- "$here/.." && pwd)"
gen="$here/generated"
www="$gen/www"
tftp="$gen/tftp"

: "${PXE_SERVER_IP:?Set PXE_SERVER_IP (LAN IP of this server)}"
mode="${PXE_DHCP_MODE:-proxy}"
range="${PXE_DHCP_RANGE:-192.168.1.100,192.168.1.200,12h}"
start=1
bundle=""
while [ $# -gt 0 ]; do
  case "$1" in
    --no-start) start=0; shift ;;
    --bundle) bundle="$2"; shift 2 ;;
    *) echo "Option inconnue : $1" >&2; exit 2 ;;
  esac
done

mkdir -p "$www/netboot" "$www/offline" "$tftp"

echo "[pxe] build netboot (nix build .#netboot)"
nix build "$repo#netboot" -o "$gen/result-netboot"
cp -fL "$gen/result-netboot/bzImage" "$www/netboot/bzImage"
cp -fL "$gen/result-netboot/initrd" "$www/netboot/initrd"
cp -fL "$gen/result-netboot/netboot.ipxe" "$gen/netboot.ipxe"

echo "[pxe] iPXE binaries (nixpkgs#ipxe)"
nix build "nixpkgs#ipxe" -o "$gen/result-ipxe"
cp -fL "$gen/result-ipxe/undionly.kpxe" "$tftp/undionly.kpxe"
cp -fL "$gen/result-ipxe/ipxe.efi" "$tftp/ipxe.efi"

if [ -n "$bundle" ]; then
  cp -f "$bundle" "$www/offline/stand-images.tar.zst"
  [ -f "$bundle.sha256" ] && cp -f "$bundle.sha256" "$www/offline/stand-images.tar.zst.sha256"
fi

# Kernel args of the NixOS netboot build: "kernel bzImage <args>"
kernel_args="$(sed -n 's/^kernel bzImage //p' "$gen/netboot.ipxe" | head -n1)"
[ -n "$kernel_args" ] || { echo "Arguments noyau introuvables dans netboot.ipxe" >&2; exit 1; }

sed -e "s|@PXE_SERVER_IP@|$PXE_SERVER_IP|g" -e "s|@KERNEL_ARGS@|$kernel_args|g" \
  "$here/boot.ipxe.template" >"$www/boot.ipxe"

if [ "$mode" = standalone ]; then
  dhcp_block="dhcp-range=$range
dhcp-boot=tag:!ipxe,undionly.kpxe
dhcp-boot=tag:ipxe,http://$PXE_SERVER_IP:8080/boot.ipxe"
else
  dhcp_block="dhcp-range=$PXE_SERVER_IP,proxy"
fi
awk -v ip="$PXE_SERVER_IP" -v block="$dhcp_block" '{ gsub(/@PXE_SERVER_IP@/, ip); gsub(/@DHCP_BLOCK@/, block); print }' \
  "$here/dnsmasq.conf.template" >"$gen/dnsmasq.conf"

echo "[pxe] artefacts prêts dans $gen (mode DHCP : $mode)"
if [ "$start" -eq 1 ]; then
  (cd "$here" && PXE_SERVER_IP="$PXE_SERVER_IP" docker compose up -d --build)
  echo "[pxe] serveur démarré : http://$PXE_SERVER_IP:8080/boot.ipxe"
fi
