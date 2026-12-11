# stand-os

OS du PC physique du Photo Stand : **NixOS + i3** en kiosque (frontend + dernière photo), réinstallable, mise à jour et démarrage Live depuis **PXE** ou **clé USB**. Une seule configuration (Flake) pour tout.

## Ce que fait le PC au démarrage

- Session `stand` automatique **sans écran de connexion** (LightDM en mode `greeter.enable = false`), i3 : avec **1 seul écran**, seul le **frontend** (Chromium `--app`) est affiché ; avec **2 écrans**, le frontend reste sur le 1ᵉʳ écran et la **dernière photo haute qualité** (`feh`, plein écran) s'affiche automatiquement sur le 2ᵉ.
- Console de secours (`Ctrl+Alt+F2`) : mot de passe local vide par défaut (Entrée) ou personnalisable via `stand.hashedPassword` ; **SSH reste strictement par clé** (`stand.sshAuthorizedKeys`, authentification par mot de passe désactivée).
- Services : `photostand` (docker compose du [stand-monorepo](https://github.com/crobasse/stand-monorepo) épinglé par `flake.lock`), `photostand-tether` (gphoto2, redémarre tout seul quand l'appareil est rebranché), `photostand-latest` (alimente la fenêtre « dernière photo » via `/api/photos?limit=1&quality=full`, rendu haute qualité watermarké identique à l'impression).
- Barre d'état : IP, conteneurs sains, appareil photo (détection USB passive), espace disque, mode (`INSTALLÉ` / `LIVE`) et profil actif.
- Raccourcis (`Mod` = touche Windows) : `Mod+Entrée` terminal (Alacritty) · `Mod+d` lanceur (Rofi) · `Mod+1..0` / `Mod+Shift+1..0` bureaux i3 (AZERTY/QWERTY) · `Mod+Shift+P` afficher/cacher la preview photo · `Mod+Shift+W` Wi-Fi (`nmtui`, + icône Wi-Fi `nm-applet` dans la barre) · `Mod+Shift+M` assistant `stand-provision` · `Mod+Shift+T` relance le tethering · `Mod+Shift+F` recharge le frontend · `Mod+f` plein écran.

## Configurer le mode de l'ISO générée

Il y a **3 façons** de choisir le mode (Live / Installer / Mettre à jour / Shell) et le profil (`primary`, `primary,print-vm`, `secondary`) :

### 1. Au démarrage de l'ISO (menu GRUB / Syslinux intégré — aucune reconstruction)

L'ISO standard (`nix build .#iso`) contient toutes les entrées directement dans son menu de boot :

- **Photo Stand - (Menu interactif)** *(défaut)* : ouvre le menu `stand-provision` sur `tty1` où l'on choisit Live (`primary` ou `secondary`), Installer/Réinstaller, Mettre à jour ou Shell.
- **Photo Stand - (Mode LIVE - PC Principal, RAM)** (`photostand.mode=live photostand.profile=primary photostand.stand_id=stand-a`)
- **Photo Stand - (Mode LIVE - PC Secondaire / Ingest, RAM)** (`photostand.mode=live photostand.profile=secondary photostand.stand_id=stand-b`)
- **Photo Stand - (Installer / Reinstaller sur disque)** (`photostand.mode=install`)
- **Photo Stand - (Mettre a jour un stand existant)** (`photostand.mode=update`)
- **Photo Stand - (Shell de secours)** (`photostand.mode=shell`)

### 2. À la génération de l'ISO (sorties prêtes à l'emploi dans `flake.nix`)

```bash
nix build .#iso -o result-iso                   # ISO polyvalente (menu interactif + entrées GRUB)
nix build .#iso-live -o result-iso-live         # Démarre directement en LIVE PC Principal (i3)
nix build .#iso-secondary -o result-iso-sec     # Démarre directement en LIVE PC Secondaire (stand-b)
```

Pour personnaliser les valeurs par défaut (`stand.profile`, `stand.standId`, `stand.liveDefaultMode`, `stand.sshAuthorizedKeys`, `stand.hashedPassword`), édite le bloc correspondant dans `flake.nix` ou `modules/base.nix`.

### 3. Par paramètres noyau (PXE / iPXE / édition `e` dans GRUB)

| Paramètre noyau | Valeurs | Effet |
|---|---|---|
| `photostand.mode=` | `menu`, `live`, `install`, `update`, `shell` | Mode au démarrage |
| `photostand.profile=` | `primary`, `primary,print-vm`, `secondary` | Profil Docker Compose (`COMPOSE_PROFILES`) |
| `photostand.stand_id=` | `stand-a`, `stand-b`, … | Dossier de capture (`STAND_ID`) |
| `photostand.bundle_url=` | `http://.../stand-images.tar.zst` | Bundle Docker hors-ligne servi par le serveur PXE |

## Disque (installation persistante)

| Partition | Rôle | Réinstallation (`--preserve-data`) |
|---|---|---|
| `STAND-ESP` 512 Mo | `/boot` (systemd-boot, 5 générations) | reformatée |
| `STAND-OS` 35 Go | `/` | reformatée |
| `STAND-DATA` reste | `/var/lib/photostand` : `.env`, `capture/`, base, minio, rabbitmq, `docker/`, VM d'impression, pilotes | **conservée** |

> Le profil et le `STAND_ID` du PC installé sont persistés dans `/var/lib/photostand/env/stand-os.conf` (`COMPOSE_PROFILES=`, `STAND_ID=`).

## Commandes courantes

```bash
# Dans le dépôt stand-os/
nix build .#iso -o result-iso            # clé USB (dd / Ventoy)
nix build .#netboot -o result-netboot    # bzImage + initrd + netboot.ipxe
nix flake check                          # évaluation + shellcheck + test VM QEMU (kiosk-vm)

# Sur le stand
sudo stand-provision install [--preserve-data|--factory] [--disk /dev/X] [--profile primary|primary,print-vm|secondary] [--stand-id ID]
sudo stand-provision update              # nixos-rebuild switch depuis GitHub, données intactes
sudo stand-provision rollback [--list]   # génération précédente
# Tout accepte --dry-run
```

## Serveur PXE

```bash
scripts/build-offline-bundle.sh ../stand-monorepo          # optionnel : images Docker hors-ligne
PXE_SERVER_IP=192.168.1.10 pxe-server/scripts/prepare-pxe.sh --bundle offline/stand-images.tar.zst
```

- `PXE_DHCP_MODE=proxy` (défaut) : ProxyDHCP, ne gêne pas le DHCP existant. `standalone` + `PXE_DHCP_RANGE=...` pour un réseau isolé.
- Menu iPXE servi sur `http://<IP>:8080/boot.ipxe` : Live Principal · Live Secondaire · Installer · Mettre à jour · Disque local (défaut 10 s) · Shell.
- Prévoir **≥ 8 Go de RAM** sur le PC booté en PXE (l'initrd contient tout le système). **Secure Boot doit être désactivé.**

## Développement local contre un monorepo non poussé

```bash
nix flake check --override-input stand-monorepo path:../stand-monorepo
```

## Hors-ligne

L'ISO et l'initrd PXE embarquent la fermeture du système installé et les inputs du flake (`/opt/stand-os-inputs/`): `nixos-install` fonctionne sans Internet. Les images Docker viennent de `stand-images.tar.zst` (`/opt/photostand-offline`, `STAND-DATA/offline`, disque `STAND-BUNDLE` ou `photostand.bundle_url=`) ; sans bundle, elles sont construites/tirées en ligne au premier démarrage.
