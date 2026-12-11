{ config, lib, pkgs, modulesPath, self, ... }:
{
  imports = [ "${modulesPath}/installer/netboot/netboot-minimal.nix" ];

  # Full offline install over PXE: embed the installed system closure in the initrd squashfs.
  netboot.storeContents = [ self.nixosConfigurations.stand.config.system.build.toplevel ];
  netboot.squashfsCompression = "zstd -Xcompression-level 6";
  systemd.tmpfiles.rules = [
    "L+ /opt/stand-os-system - - - - ${self.nixosConfigurations.stand.config.system.build.toplevel}"
  ];
}
