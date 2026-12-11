{ config, lib, pkgs, self, inputs, ... }:

# Common to USB ISO and PXE netboot. Kernel parameters supported on /proc/cmdline:
#   photostand.mode=menu|live|install|update|shell
#   photostand.profile=primary|primary,print-vm|secondary
#   photostand.stand_id=stand-a|stand-b|...
#   photostand.bundle_url=http://.../stand-images.tar.zst
let
  cfg = config.stand;
  s = import ../scripts.nix { inherit pkgs lib; };
in
{
  options.stand.liveDefaultMode = lib.mkOption {
    type = lib.types.enum [ "menu" "live" "install" "update" "shell" ];
    default = "menu";
    description = ''
      Default boot mode on live media (ISO / PXE) when photostand.mode= is not
      passed on the kernel command line.
    '';
  };

  config = {
    # CRITICAL: Never default to graphical.target on live media!
    # systemd's upstream graphical.target unconditionally has Wants=display-manager.service,
    # which would launch LightDM on boot and hijack tty1 from photostand-boot-menu.
    systemd.defaultUnit = lib.mkForce "multi-user.target";

    # Live: Docker & X11 only start when entering photostand-live.target.
    virtualisation.docker.enableOnBoot = false;
    systemd.services.photostand.wantedBy = lib.mkForce [ "photostand-live.target" ];
    systemd.services.photostand-tether.wantedBy = lib.mkForce [ "photostand-live.target" ];
    systemd.services.photostand-latest.wantedBy = lib.mkForce [ "photostand-live.target" ];
    systemd.services.display-manager = {
      wantedBy = lib.mkForce [ "photostand-live.target" ];
      conflicts = [ "photostand-boot-menu.service" ];
      after = [ "photostand-boot-menu.service" ];
    };

    # Data lives in RAM unless a disk labelled STAND-DATA is plugged in.
    systemd.services.photostand-live-data = {
      description = "Photo Stand live data (tmpfs or external STAND-DATA disk)";
      before = [ "docker.service" "photostand.service" ];
      requiredBy = [ "photostand.service" ];
      environment.DATA_DIR = cfg.dataDir;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${s.stand-live-data}/bin/stand-live-data";
      };
    };
    systemd.services.photostand.after = [ "photostand-live-data.service" ];
    systemd.services.docker.after = [ "photostand-live-data.service" ];

    systemd.targets.photostand-live = {
      description = "Photo Stand live session";
      wants = [ "photostand.service" "photostand-tether.service" "photostand-latest.service" "display-manager.service" ];
    };

    # Boot straight into the live session when mode is live.
    systemd.services.photostand-live-auto = {
      description = "Start the live session (photostand.mode=live)";
      wantedBy = [ "multi-user.target" ];
      unitConfig.ConditionKernelCommandLine =
        if cfg.liveDefaultMode == "live" then
          [ "!photostand.mode=menu" "!photostand.mode=install" "!photostand.mode=update" "!photostand.mode=shell" ]
        else
          "photostand.mode=live";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pkgs.systemd}/bin/systemctl start --no-block photostand-live.target";
      };
    };

    # Menu / install / update on tty1 (instant start, even completely offline).
    systemd.services.photostand-boot-menu = {
      description = "Photo Stand boot menu";
      wantedBy = [ "multi-user.target" ];
      conflicts = [ "getty@tty1.service" "autovt@tty1.service" ];
      after = [ "systemd-user-sessions.service" "getty@tty1.service" ];
      unitConfig.ConditionKernelCommandLine =
        if cfg.liveDefaultMode == "live" || cfg.liveDefaultMode == "shell" then
          [ "|photostand.mode=menu" "|photostand.mode=install" "|photostand.mode=update" ]
        else
          [ "!photostand.mode=live" "!photostand.mode=shell" ];
      environment = {
        STAND_OS_FLAKE = "/opt/stand-os";
        STAND_DEFAULT_BOOT_MODE = cfg.liveDefaultMode;
        STAND_DEFAULT_PROFILE = cfg.profile;
        STAND_DEFAULT_ID = cfg.standId;
      };
      path = [
        config.nix.package
        pkgs.bashInteractive
        pkgs.git
        "/run/current-system/sw"
      ];
      serviceConfig = {
        ExecStart = "${s.stand-provision}/bin/stand-provision boot";
        StandardInput = "tty-force";
        StandardOutput = "tty";
        StandardError = "tty";
        TTYPath = "/dev/tty1";
        TTYReset = true;
        TTYVHangup = true;
        Restart = "no";
      };
    };

    # Marker + offline sources (flake and its pinned inputs live in the image).
    systemd.tmpfiles.rules = [
      "f /run/photostand-live 0644 root root -"
      "L+ /opt/stand-os - - - - ${self}"
      "d /opt/stand-os-inputs 0755 root root -"
      "L+ /opt/stand-os-inputs/nixpkgs - - - - ${inputs.nixpkgs}"
      "L+ /opt/stand-os-inputs/stand-monorepo - - - - ${inputs.stand-monorepo}"
    ];
    system.extraDependencies = [ self inputs.nixpkgs inputs.stand-monorepo ];

    environment.systemPackages = [ pkgs.dosfstools pkgs.gptfdisk pkgs.parted ];
  };
}
