{ config, lib, pkgs, self, standMonorepo, ... }:

let
  cfg = config.stand;
  s = import ../scripts.nix { inherit pkgs lib; };
  dockerPkg = config.virtualisation.docker.package;
  effectiveEnv = "/run/photostand-effective.env";
  commonEnv = {
    DATA_DIR = cfg.dataDir;
    MONOREPO = "${standMonorepo}";
    STAND_ID = cfg.standId;
    COMPOSE_PROFILES = cfg.profile;
  };

  composeExec = action: pkgs.writeShellScript "photostand-compose-${action}" ''
    set -eu
    if [ -f "${effectiveEnv}" ]; then
      set -a
      # shellcheck disable=SC1091
      . "${effectiveEnv}"
      set +a
    fi
    export COMPOSE_PROJECT_NAME="''${COMPOSE_PROJECT_NAME:-photostand}"
    export COMPOSE_PROFILES="''${COMPOSE_PROFILES:-''${PROFILE:-${cfg.profile}}}"
    exec ${dockerPkg}/bin/docker compose \
      --project-directory "${cfg.dataDir}/runtime/infra" \
      ${if action == "up" then "up -d --remove-orphans" else "down"}
  '';
in
{
  virtualisation.docker = {
    enable = true;
    # Whole docker state (postgres, minio, rabbitmq, print-vm disk) lives on STAND-DATA.
    daemon.settings.data-root = "${cfg.dataDir}/docker";
    autoPrune = {
      enable = true;
      dates = "weekly";
    };
  };

  systemd.tmpfiles.rules = [
    "d ${cfg.dataDir} 0755 root root -"
  ];

  # data-root must be mounted before Docker starts (when on a separate STAND-DATA partition).
  systemd.services.docker.unitConfig.RequiresMountsFor =
    lib.mkIf cfg.separateDataPartition cfg.dataDir;

  environment.systemPackages = [
    s.stand-provision
    s.stand-preload-images
    dockerPkg
  ];

  # Main stack: resolve effective profile/stand-id, sync monorepo -> runtime,
  # load offline images, `docker compose up -d`.
  systemd.services.photostand = {
    description = "Photo Stand (docker compose stack)";
    wantedBy = [ "multi-user.target" ];
    after = [ "docker.service" "network-online.target" ];
    requires = [ "docker.service" ];
    wants = [ "network-online.target" ];
    path = [ dockerPkg pkgs.coreutils pkgs.curl pkgs.zstd ];
    environment = commonEnv // {
      COMPOSE_PROJECT_NAME = "photostand";
      EFFECTIVE_ENV = effectiveEnv;
    };
    unitConfig.RequiresMountsFor = lib.mkIf cfg.separateDataPartition cfg.dataDir;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      TimeoutStartSec = "infinity"; # first online boot builds the images
      ExecStartPre = [
        "${s.stand-prepare}/bin/stand-prepare"
        "${s.stand-preload-images}/bin/stand-preload-images"
      ];
      ExecStart = "${composeExec "up"}";
      ExecStop = "${composeExec "down"}";
      TimeoutStopSec = "2min";
    };
  };

  # USB tethering: restarts by itself when the camera is (re)plugged.
  systemd.services.photostand-tether = {
    description = "Photo Stand USB camera tethering (gphoto2)";
    wantedBy = [ "multi-user.target" ];
    after = [ "photostand.service" ];
    wants = [ "photostand.service" ];
    path = [ pkgs.gphoto2 pkgs.coreutils pkgs.gawk ];
    environment = {
      STAND_ID = cfg.standId;
    };
    unitConfig.StartLimitIntervalSec = 0;
    serviceConfig = {
      User = "stand";
      Group = "users";
      SupplementaryGroups = [ "plugdev" ];
      EnvironmentFile = [
        "-${cfg.dataDir}/env/stand-os.conf"
        "-${effectiveEnv}"
      ];
      ExecStart = pkgs.writeShellScript "photostand-tether" ''
        # CAPTURE_DIR must follow STAND_ID if stand-os.conf or live cmdline overrides it
        export CAPTURE_DIR="${cfg.dataDir}/capture/$STAND_ID"
        # Canon EOS: capturing to internal RAM freezes the body in BUSY.
        # Store on the memory card (also keeps a backup copy) - ignored by bodies without it.
        gphoto2 --set-config capturetarget=1 >/dev/null 2>&1 || true
        exec ${cfg.dataDir}/runtime/infra/scripts/tether-linux.sh --keep
      '';
      # gphoto2 --capture-tethered cleanly closes the PTP session on SIGINT (not SIGTERM),
      # preventing 90s hangs on nixos-rebuild switch and avoiding cameras stuck in BUSY mode.
      KillSignal = "SIGINT";
      TimeoutStopSec = 5;
      SuccessExitStatus = [ 0 130 ];
      Restart = "always";
      RestartSec = 3;
    };
  };
}
