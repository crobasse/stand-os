{
  description = "Photo Stand OS (Association Ephemere) - NixOS + i3 kiosk, installable, updatable, live (ISO + PXE)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Applicative stack (infra/, services/, frontend/) pinned by flake.lock.
    stand-monorepo = {
      url = "github:crobasse/stand-monorepo";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, stand-monorepo, ... }@inputs:
    let
      system = "x86_64-linux";
      lib = nixpkgs.lib;
      pkgs = nixpkgs.legacyPackages.${system};
      scripts = import ./scripts.nix { inherit pkgs lib; };

      mkSystem = extraModules: lib.nixosSystem {
        inherit system;
        specialArgs = {
          inherit inputs self;
          standMonorepo = stand-monorepo;
        };
        modules = [ ./modules ] ++ extraModules;
      };

      mkLiveIso = extraModules: mkSystem ([
        ./modules/live-media.nix
        ./modules/live-iso.nix
      ] ++ extraModules);

      standInstalled = mkSystem [ ./modules/disks.nix ];
      standDualboot = mkSystem [
        ./modules/disks.nix
        { stand.separateDataPartition = false; }
      ];
      standLiveIso = mkLiveIso [ ];
      standLiveIsoDirect = mkLiveIso [
        {
          stand.liveDefaultMode = "live";
          image.fileName = lib.mkForce "stand-os-live-x86_64.iso";
          isoImage.configurationName = lib.mkForce "(Mode LIVE - PC Principal, auto)";
        }
      ];
      standLiveIsoSecondary = mkLiveIso [
        {
          stand.liveDefaultMode = "live";
          stand.profile = "secondary";
          stand.standId = "stand-b";
          image.fileName = lib.mkForce "stand-os-secondary-x86_64.iso";
          isoImage.configurationName = lib.mkForce "(Mode LIVE - PC Secondaire, auto)";
        }
      ];
      standLiveNetboot = mkSystem [
        ./modules/live-media.nix
        ./modules/live-netboot.nix
      ];

      discard = builtins.unsafeDiscardStringContext;
    in
    {
      nixosConfigurations = {
        # Installed on the physical disk (systemd-boot, native rollback)
        stand = standInstalled;
        # Dual-boot / 2-partition install (STAND-ESP + STAND-OS only, data on '/')
        stand-dualboot = standDualboot;
        # Boot media: USB ISO (interactive menu + GRUB entries) and PXE netboot
        stand-live-iso = standLiveIso;
        stand-live-iso-direct = standLiveIsoDirect;
        stand-live-iso-secondary = standLiveIsoSecondary;
        stand-live-netboot = standLiveNetboot;
      };

      packages.${system} = {
        # Multi-mode ISO: interactive menu by default + GRUB/Syslinux entries for Live/Install/Update/Shell
        iso = standLiveIso.config.system.build.isoImage;
        # Pre-configured ISOs that boot straight into Live kiosk mode
        iso-live = standLiveIsoDirect.config.system.build.isoImage;
        iso-secondary = standLiveIsoSecondary.config.system.build.isoImage;
        netboot = pkgs.symlinkJoin {
          name = "stand-os-netboot";
          paths = [
            standLiveNetboot.config.system.build.netbootRamdisk
            standLiveNetboot.config.system.build.kernel
            standLiveNetboot.config.system.build.netbootIpxeScript
          ];
        };
        inherit (scripts) stand-provision;
        default = standInstalled.config.system.build.toplevel;
      };

      apps.${system}.stand-provision = {
        type = "app";
        program = "${scripts.stand-provision}/bin/stand-provision";
        meta.description = "Photo Stand provisioning assistant (install, reinstall, update, rollback)";
      };

      formatter.${system} = pkgs.nixpkgs-fmt;

      checks.${system} = {
        # Evaluation of every system configuration (no heavy build).
        eval-configs = pkgs.runCommand "stand-os-eval-configs" { } ''
          {
            echo ${discard standInstalled.config.system.build.toplevel.drvPath}
            echo ${discard standDualboot.config.system.build.toplevel.drvPath}
            echo ${discard standLiveIso.config.system.build.toplevel.drvPath}
            echo ${discard standLiveIsoDirect.config.system.build.toplevel.drvPath}
            echo ${discard standLiveIsoSecondary.config.system.build.toplevel.drvPath}
            echo ${discard standLiveNetboot.config.system.build.toplevel.drvPath}
          } > $out
        '';
        # writeShellApplication runs shellcheck at build time on every script.
        scripts = pkgs.linkFarm "stand-os-scripts" (lib.mapAttrsToList
          (name: path: { inherit name path; })
          scripts);
        # Automated QEMU VM test: verifies greeterless LightDM autologin, i3,
        # live boot menu isolation on tty1, and transition into live kiosk mode.
        kiosk-vm = import ./tests/kiosk-vm.nix { inherit pkgs lib inputs self; };
      };
    };
}
