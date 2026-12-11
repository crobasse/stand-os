#!/usr/bin/env bash
# Photo Stand provisioning assistant: install / reinstall / update / rollback.
#
#   stand-provision menu
#   stand-provision boot                      (reads photostand.mode= from the kernel cmdline)
#   stand-provision install [--disk /dev/X] [--preserve-data | --factory]
#                           [--profile primary|primary,print-vm|secondary] [--stand-id ID]
#                           [--flake REF] [--yes] [--dry-run]
#   stand-provision update  [--flake REF] [--dry-run]
#   stand-provision rollback [--list] [--dry-run]
#
# Disk layout (GPT): STAND-ESP 512M | STAND-OS 35G | STAND-DATA (rest, never reformatted by --preserve-data)

DRY=0
YES=0
DATA_MNT=/var/lib/photostand
LIVE_MARKER=/run/photostand-live

log() { printf '\033[1;34m[stand]\033[0m %s\n' "$*"; }
err() { printf '\033[1;31m[stand] ERREUR:\033[0m %s\n' "$*" >&2; }
run() {
  if [ "$DRY" -eq 1 ]; then
    printf '+ %s\n' "$*"
  else
    "$@"
  fi
}

is_live() { [ -e "$LIVE_MARKER" ]; }

usage() {
  cat <<'EOF'
stand-provision menu | boot
stand-provision install [--disk /dev/X] [--preserve-data | --factory]
                        [--profile primary|primary,print-vm|secondary] [--stand-id ID]
                        [--flake REF] [--yes] [--dry-run]
stand-provision update   [--flake REF] [--dry-run]
stand-provision rollback [--list] [--dry-run]
EOF
}

default_flake() {
  if [ -n "${STAND_OS_FLAKE:-}" ]; then
    printf '%s' "$STAND_OS_FLAKE"
  elif is_live && [ -e /opt/stand-os ]; then
    printf '%s' /opt/stand-os
  else
    printf '%s' github:crobasse/stand-os
  fi
}

confirm() {
  [ "$YES" -eq 1 ] && return 0
  local ans
  read -r -p "$1 [o/N] " ans
  [ "$ans" = "o" ] || [ "$ans" = "O" ] || [ "$ans" = "y" ] || [ "$ans" = "Y" ]
}

boot_parent_disk() {
  local src
  src="$(findmnt -no SOURCE /iso 2>/dev/null || true)"
  [ -n "$src" ] || return 0
  lsblk -no PKNAME "$src" 2>/dev/null | head -n1
}

list_disks() {
  local boot
  boot="$(boot_parent_disk)"
  lsblk -dpno NAME,SIZE,MODEL,TRAN,TYPE | awk '$NF == "disk"' | while read -r line; do
    name="${line%% *}"
    [ -n "$boot" ] && [ "$name" = "/dev/$boot" ] && continue
    printf '%s\n' "$line"
  done
}

pick_disk() {
  local lines=() choice
  mapfile -t lines < <(list_disks)
  if [ "${#lines[@]}" -eq 0 ]; then
    err "Aucun disque interne détecté."
    return 1
  fi
  echo "Disques disponibles :" >&2
  local i=1
  for l in "${lines[@]}"; do
    printf '  %d) %s\n' "$i" "$l" >&2
    i=$((i + 1))
  done
  read -r -p "Numéro du disque cible : " choice
  [ "$choice" -ge 1 ] && [ "$choice" -le "${#lines[@]}" ] || { err "Choix invalide"; return 1; }
  printf '%s' "${lines[$((choice - 1))]%% *}"
}

pick_profile_interactive() {
  local allow_vm="${1:-1}"
  echo "Profil du stand :" >&2
  echo "  1) PC Principal Linux (primary) [défaut]" >&2
  if [ "$allow_vm" -eq 1 ]; then
    echo "  2) PC Principal + VM Windows imprimante (primary,print-vm)" >&2
    echo "  3) PC Secondaire / Ingest seul (secondary)" >&2
  else
    echo "  2) PC Secondaire / Ingest seul (secondary)" >&2
  fi
  local c
  read -r -p "Choix [1] : " c
  if [ "$allow_vm" -eq 1 ]; then
    case "${c:-1}" in
      1) printf '%s' "primary" ;;
      2) printf '%s' "primary,print-vm" ;;
      3) printf '%s' "secondary" ;;
      *) err "Choix invalide"; return 1 ;;
    esac
  else
    case "${c:-1}" in
      1) printf '%s' "primary" ;;
      2) printf '%s' "secondary" ;;
      *) err "Choix invalide"; return 1 ;;
    esac
  fi
}

write_conf() {
  local profile="$1" stand_id="$2"
  run mkdir -p "$DATA_MNT_ROOT/env"
  if [ "$DRY" -eq 1 ]; then
    echo "+ write $DATA_MNT_ROOT/env/stand-os.conf (COMPOSE_PROFILES=$profile STAND_ID=$stand_id)"
  else
    printf 'COMPOSE_PROFILES=%s\nPROFILE=%s\nSTAND_ID=%s\n' "$profile" "$profile" "$stand_id" >"$DATA_MNT_ROOT/env/stand-os.conf"
  fi
}

cmd_install() {
  local disk="" mode="" profile="" stand_id="" flake
  local profile_set=0 stand_id_set=0 flake_set=0
  flake="$(default_flake)"
  while [ $# -gt 0 ]; do
    case "$1" in
      --disk) disk="$2"; shift 2 ;;
      --preserve-data) mode=preserve; shift ;;
      --factory) mode=factory; shift ;;
      --profile) profile="$2"; profile_set=1; shift 2 ;;
      --stand-id) stand_id="$2"; stand_id_set=1; shift 2 ;;
      --flake) flake="$2"; flake_set=1; shift 2 ;;
      --yes) YES=1; shift ;;
      --dry-run) DRY=1; shift ;;
      *) err "Option inconnue : $1"; return 2 ;;
    esac
  done

  if [ "$DRY" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then err "root requis (sudo)"; return 1; fi
  if [ "$DRY" -eq 0 ] && [ ! -d /sys/firmware/efi ]; then
    err "Démarrage en mode Legacy BIOS détecté : redémarre la clé USB en mode UEFI (et désactive Secure Boot)."
    return 1
  fi

  if [ -z "$mode" ]; then
    if [ -e /dev/disk/by-label/STAND-DATA ]; then
      echo "1) Réinstaller l'OS en CONSERVANT les données (photos, base, .env, print-vm)"
      echo "2) Installation usine (EFFACE TOUT le disque)"
      local c
      read -r -p "Choix : " c
      case "$c" in 1) mode=preserve ;; 2) mode=factory ;; *) err "Choix invalide"; return 1 ;; esac
    else
      mode=factory
      log "Aucune partition STAND-DATA trouvée : installation usine."
    fi
  fi

  if [ "$profile_set" -eq 0 ]; then
    if [ "$YES" -eq 1 ]; then
      profile="${STAND_DEFAULT_PROFILE:-primary}"
    else
      profile="$(pick_profile_interactive 1)"
    fi
  fi

  if [ "$stand_id_set" -eq 0 ]; then
    local default_id="${STAND_DEFAULT_ID:-stand-a}"
    [ "$profile" = "secondary" ] && default_id="stand-b"
    if [ "$YES" -eq 1 ]; then
      stand_id="$default_id"
    else
      read -r -p "Identifiant du stand (STAND_ID) [$default_id] : " stand_id
      stand_id="${stand_id:-$default_id}"
    fi
  fi

  if [ "$mode" = preserve ]; then
    [ -e /dev/disk/by-label/STAND-DATA ] || { err "Partition STAND-DATA introuvable : impossible de conserver les données."; return 1; }
    for p in STAND-ESP STAND-OS; do
      [ -e "/dev/disk/by-partlabel/$p" ] || { err "Partition GPT $p introuvable (disque non installé par stand-provision ?)"; return 1; }
    done
    log "Mode conservation des données : seules STAND-ESP et STAND-OS seront reformatées."
  else
    [ -n "$disk" ] || disk="$(pick_disk)"
    [ -b "$disk" ] || [ "$DRY" -eq 1 ] || { err "$disk n'est pas un disque bloc"; return 1; }
    log "INSTALLATION USINE : tout le contenu de $disk sera effacé."
    if [ "$YES" -ne 1 ]; then
      local typed
      read -r -p "Tape EFFACER pour confirmer : " typed
      [ "$typed" = "EFFACER" ] || { err "Annulé."; return 1; }
    fi
  fi

  log "Profil : $profile | STAND_ID : $stand_id | Flake : $flake"
  confirm "Lancer l'installation ?" || { err "Annulé."; return 1; }

  if [ "$DRY" -eq 0 ] && mountpoint -q /mnt 2>/dev/null; then
    umount -R /mnt || { err "Impossible de démonter /mnt avant l'installation."; return 1; }
  fi

  if [ "$mode" = factory ]; then
    run wipefs -a "$disk" || { err "Échec de wipefs sur $disk"; return 1; }
    run sgdisk --zap-all "$disk" || { err "Échec de sgdisk --zap-all sur $disk"; return 1; }
    run sgdisk \
      -n1:0:+512M -t1:ef00 -c1:STAND-ESP \
      -n2:0:+35G -t2:8300 -c2:STAND-OS \
      -n3:0:0 -t3:8300 -c3:STAND-DATA "$disk" || { err "Échec du partitionnement de $disk"; return 1; }
    run partprobe "$disk" || true
    run udevadm settle || true
    run mkfs.vfat -F32 -n STAND-ESP /dev/disk/by-partlabel/STAND-ESP || { err "Échec du formatage STAND-ESP"; return 1; }
    run mkfs.ext4 -F -L STAND-OS /dev/disk/by-partlabel/STAND-OS || { err "Échec du formatage STAND-OS"; return 1; }
    run mkfs.ext4 -F -L STAND-DATA /dev/disk/by-partlabel/STAND-DATA || { err "Échec du formatage STAND-DATA"; return 1; }
  else
    run mkfs.vfat -F32 -n STAND-ESP /dev/disk/by-partlabel/STAND-ESP || { err "Échec du formatage STAND-ESP"; return 1; }
    run mkfs.ext4 -F -L STAND-OS /dev/disk/by-partlabel/STAND-OS || { err "Échec du formatage STAND-OS"; return 1; }
  fi
  run udevadm settle || true

  if ! mount_target; then
    err "Impossible de monter les partitions cibles sur /mnt."
    [ "$DRY" -eq 0 ] && umount -R /mnt 2>/dev/null || true
    return 1
  fi
  DATA_MNT_ROOT="/mnt$DATA_MNT"
  # Keep existing stand-os.conf on --preserve-data unless --profile/--stand-id were given
  if [ "$mode" = factory ] || [ "$profile_set" -eq 1 ] || [ "$stand_id_set" -eq 1 ] || [ ! -f "$DATA_MNT_ROOT/env/stand-os.conf" ]; then
    write_conf "$profile" "$stand_id" || {
      err "Impossible d'écrire stand-os.conf."
      [ "$DRY" -eq 0 ] && umount -R /mnt 2>/dev/null || true
      return 1
    }
  fi

  local install_args=()
  if [ "$flake_set" -eq 0 ] && [ "$flake" = "/opt/stand-os" ] && [ -e /opt/stand-os-system ]; then
    local prebuilt_system
    prebuilt_system="$(readlink -f /opt/stand-os-system)"
    install_args=(--root /mnt --no-root-passwd --no-channel-copy --system "$prebuilt_system")
  elif [ "$flake" = "/opt/stand-os" ] && [ -d /opt/stand-os-inputs/nixpkgs ] && [ -d /opt/stand-os-inputs/stand-monorepo ]; then
    local flake_real np_real mr_real
    flake_real="$(readlink -f "$flake")"
    np_real="$(readlink -f /opt/stand-os-inputs/nixpkgs)"
    mr_real="$(readlink -f /opt/stand-os-inputs/stand-monorepo)"
    install_args=(
      --root /mnt --no-root-passwd --no-channel-copy
      --flake "path:${flake_real}#stand"
      --no-write-lock-file
      --override-input nixpkgs "path:${np_real}"
      --override-input stand-monorepo "path:${mr_real}"
    )
  else
    install_args=(--root /mnt --no-root-passwd --no-channel-copy --flake "$flake#stand")
  fi

  if ! run nixos-install "${install_args[@]}"; then
    err "nixos-install a échoué."
    [ "$DRY" -eq 0 ] && umount -R /mnt 2>/dev/null || true
    return 1
  fi

  if [ "$DRY" -eq 0 ] && [ ! -f /mnt/boot/EFI/systemd/systemd-bootx64.efi ]; then
    err "Bootloader systemd-boot absent de STAND-ESP (/mnt/boot/EFI/systemd/systemd-bootx64.efi)."
    umount -R /mnt 2>/dev/null || true
    return 1
  fi

  copy_bundle
  run umount -R /mnt || { err "Échec du démontage de /mnt."; return 1; }
  log "Installation terminée. Redémarre sur le disque interne (retire la clé USB / quitte le PXE)."
}

mount_target() {
  run mount /dev/disk/by-label/STAND-OS /mnt || return 1
  run mkdir -p /mnt/boot "/mnt$DATA_MNT" || return 1
  run mount /dev/disk/by-label/STAND-ESP /mnt/boot || return 1
  run mount /dev/disk/by-label/STAND-DATA "/mnt$DATA_MNT" || return 1
}

copy_bundle() {
  run mkdir -p "/mnt$DATA_MNT/offline"
  local url
  url="$(tr ' ' '\n' </proc/cmdline | sed -n 's/^photostand\.bundle_url=//p' | head -n1)"
  if [ -f /opt/photostand-offline/stand-images.tar.zst ]; then
    run cp /opt/photostand-offline/stand-images.tar.zst "/mnt$DATA_MNT/offline/"
  elif [ -n "$url" ]; then
    run curl -fsSL -o "/mnt$DATA_MNT/offline/stand-images.tar.zst" "$url" || log "Bundle Docker indisponible : les images seront récupérées en ligne au premier démarrage."
  fi
}

cmd_update() {
  local flake flake_set=0
  flake="$(default_flake)"
  while [ $# -gt 0 ]; do
    case "$1" in
      --flake) flake="$2"; flake_set=1; shift 2 ;;
      --yes) YES=1; shift ;;
      --dry-run) DRY=1; shift ;;
      *) err "Option inconnue : $1"; return 2 ;;
    esac
  done
  if [ "$DRY" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then err "root requis (sudo)"; return 1; fi

  if is_live; then
    log "Mise à jour depuis un média de démarrage : réinstallation de l'OS sur le disque existant, données conservées."
    local args=(--preserve-data)
    [ "$flake_set" -eq 1 ] && args+=(--flake "$flake")
    [ "$YES" -eq 1 ] && args+=(--yes)
    [ "$DRY" -eq 1 ] && args+=(--dry-run)
    cmd_install "${args[@]}"
  else
    log "Mise à jour du système installé depuis $flake"
    run nixos-rebuild switch --flake "$flake#stand" --refresh || return 1
    run systemctl restart photostand || return 1
    log "Terminé. Retour arrière possible : stand-provision rollback"
  fi
}

cmd_rollback() {
  local list=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --list) list=1; shift ;;
      --dry-run) DRY=1; shift ;;
      --yes) YES=1; shift ;;
      *) err "Option inconnue : $1"; return 2 ;;
    esac
  done
  if is_live; then err "Rollback indisponible en mode Live/PXE (sélectionne la génération dans systemd-boot)."; return 1; fi
  if [ "$list" -eq 1 ]; then
    run nixos-rebuild list-generations || return 1
    return 0
  fi
  confirm "Revenir à la génération précédente ?" || return 1
  run nixos-rebuild switch --rollback || return 1
  run systemctl restart photostand || return 1
}

start_live_interactive() {
  if ! is_live; then
    err "Le mode Live n'est disponible que depuis le média de démarrage."
    return 1
  fi
  local profile stand_id default_id
  profile="$(pick_profile_interactive 0)" || return 1
  default_id="${STAND_DEFAULT_ID:-stand-a}"
  [ "$profile" = "secondary" ] && default_id="stand-b"
  read -r -p "Identifiant du stand (STAND_ID) [$default_id] : " stand_id
  stand_id="${stand_id:-$default_id}"
  printf 'COMPOSE_PROFILES=%s\nPROFILE=%s\nSTAND_ID=%s\n' "$profile" "$profile" "$stand_id" >/run/photostand-live.conf
  log "Démarrage du mode LIVE ($profile / $stand_id)..."
  systemctl start --no-block photostand-live.target
  return 0
}

run_menu_action() {
  if ! "$@"; then
    err "L'opération a échoué (voir le message ci-dessus)."
    read -r -p "Appuie sur Entrée pour revenir au menu..." || true
  fi
}

cmd_menu() {
  while true; do
    echo
    echo "=== Photo Stand (Association Éphémère) ==="
    echo "1) Démarrer en mode LIVE (sans installation)"
    echo "2) Installer / Réinstaller le stand"
    echo "3) Mettre à jour le stand"
    echo "4) Revenir à la version précédente (rollback)"
    echo "5) Shell de secours"
    echo "6) Redémarrer"
    echo "7) Configurer le Wi-Fi / réseau (nmtui)"
    local c
    read -r -p "Choix : " c
    case "$c" in
      1) start_live_interactive && return 0 ;;
      2) run_menu_action cmd_install ;;
      3) run_menu_action cmd_update ;;
      4) run_menu_action cmd_rollback ;;
      5) bash -l || true ;;
      6) systemctl reboot ;;
      7) nmtui || true ;;
      *) err "Choix invalide" ;;
    esac
  done
}

cmd_boot() {
  local mode
  mode="$(tr ' ' '\n' </proc/cmdline | sed -n 's/^photostand\.mode=//p' | tail -n1)"
  mode="${mode:-${STAND_DEFAULT_BOOT_MODE:-menu}}"
  case "$mode" in
    install) run_menu_action cmd_install; cmd_menu ;;
    update) run_menu_action cmd_update; cmd_menu ;;
    *) cmd_menu ;;
  esac
}

main() {
  local sub="${1:-menu}"
  [ $# -gt 0 ] && shift
  case "$sub" in
    menu) cmd_menu ;;
    boot) cmd_boot ;;
    install) cmd_install "$@" ;;
    update) cmd_update "$@" ;;
    rollback) cmd_rollback "$@" ;;
    -h | --help | help) usage ;;
    *) err "Sous-commande inconnue : $sub"; return 2 ;;
  esac
}

main "$@"
