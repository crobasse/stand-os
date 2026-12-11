{ config, lib, pkgs, modulesPath, self, ... }:
{
  imports = [ "${modulesPath}/installer/cd-dvd/installation-cd-base.nix" ];

  networking.wireless.enable = lib.mkForce false; # NetworkManager is used (see base.nix)
  image.fileName = lib.mkDefault "stand-os-x86_64.iso";
  isoImage.volumeID = lib.mkForce "STAND_OS";
  isoImage.makeEfiBootable = true;
  isoImage.makeUsbBootable = true;
  isoImage.prependToMenuLabel = lib.mkDefault "Photo Stand - ";
  isoImage.configurationName = lib.mkDefault "(Menu interactif)";
  # Full offline install: embed the installed system closure on the ISO.
  isoImage.storeContents = [ self.nixosConfigurations.stand.config.system.build.toplevel ];
  systemd.tmpfiles.rules = [
    "L+ /opt/stand-os-system - - - - ${self.nixosConfigurations.stand.config.system.build.toplevel}"
  ];

  # Direct boot entries in GRUB (UEFI) and ISOLINUX (BIOS) menus on the ISO.
  # Each specialisation shares the same kernel/initrd/store (negligible extra ISO size).
  specialisation = {
    "01-live-primary".configuration = {
      isoImage.configurationName = "(Mode LIVE - PC Principal, RAM)";
      boot.kernelParams = [
        "photostand.mode=live"
        "photostand.profile=primary"
        "photostand.stand_id=stand-a"
      ];
    };
    "02-live-secondary".configuration = {
      isoImage.configurationName = "(Mode LIVE - PC Secondaire / Ingest, RAM)";
      boot.kernelParams = [
        "photostand.mode=live"
        "photostand.profile=secondary"
        "photostand.stand_id=stand-b"
      ];
    };
    "03-install".configuration = {
      isoImage.configurationName = "(Installer / Reinstaller sur disque)";
      boot.kernelParams = [ "photostand.mode=install" ];
    };
    "04-update".configuration = {
      isoImage.configurationName = "(Mettre a jour un stand existant)";
      boot.kernelParams = [ "photostand.mode=update" ];
    };
    "05-shell".configuration = {
      isoImage.configurationName = "(Shell de secours)";
      boot.kernelParams = [ "photostand.mode=shell" ];
    };
  };
}
