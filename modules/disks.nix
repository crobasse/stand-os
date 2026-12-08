{ config, lib, pkgs, ... }:

# Installed system layout: 3 partitions identified by label.
#   STAND-ESP  (FAT32, 512 MiB) -> /boot                  systemd-boot + rollback generations
#   STAND-OS   (ext4,  35 GiB)  -> /                      NixOS (reformatted on reinstall)
#   STAND-DATA (ext4,  rest)    -> /var/lib/photostand    photos, DB, secrets, docker, print-vm (preserved)
# Partitioning is done by `stand-provision install` (see scripts/stand-provision.sh).
{
  fileSystems = {
    "/" = {
      device = "/dev/disk/by-label/STAND-OS";
      fsType = "ext4";
    };
    "/boot" = {
      device = "/dev/disk/by-label/STAND-ESP";
      fsType = "vfat";
      options = [ "umask=0077" ];
    };
  } // lib.optionalAttrs config.stand.separateDataPartition {
    ${config.stand.dataDir} = {
      device = "/dev/disk/by-label/STAND-DATA";
      fsType = "ext4";
      options = [ "noatime" "nofail" ];
    };
  };

  boot.loader = {
    systemd-boot = {
      enable = true;
      configurationLimit = 5; # 5 generations kept for rollback
      editor = false;
    };
    efi.canTouchEfiVariables = true;
  };

  boot.initrd.availableKernelModules = [
    "xhci_pci" "ehci_pci" "ahci" "nvme" "usbhid" "usb_storage" "sd_mod" "sdhci_pci" "rtsx_pci_sdmmc" "virtio_pci" "virtio_blk"
  ];
}
