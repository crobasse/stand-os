#!/usr/bin/env bash
# i3bar plain-text status: IP | Docker | Camera | Disk | Mode
while true; do
  ip="$(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n1)"
  ctr="$(docker ps --filter health=healthy -q 2>/dev/null | wc -l)"
  # Passive USB class 06 (PTP / Still Image) check — never interferes with gphoto2 tether.
  if grep -qs '^06$' /sys/bus/usb/devices/*/bInterfaceClass 2>/dev/null; then
    cam="Appareil: connecté"
  else
    cam="Appareil: en attente"
  fi
  disk="$(df -h --output=avail /var/lib/photostand 2>/dev/null | tail -n1 | tr -d ' ')"
  prof=""
  if [ -f /run/photostand-effective.env ]; then
    prof="$(awk -F= '/^COMPOSE_PROFILES=/{print $2; exit}' /run/photostand-effective.env)"
  fi
  if [ -e /run/photostand-live ]; then mode="LIVE"; else mode="INSTALLÉ"; fi
  echo "IP ${ip:-?} | Docker ${ctr} sains | ${cam} | Disque ${disk:-?} libres | ${mode}${prof:+ (${prof})}"
  sleep 5
done
