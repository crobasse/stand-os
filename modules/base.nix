{ config, lib, pkgs, ... }:

let
  cfg = config.stand;
in
{
  options.stand = {
    profile = lib.mkOption {
      type = lib.types.str;
      default = "primary";
      example = "primary,print-vm";
      description = ''
        Docker Compose profiles to start (primary, primary,print-vm, secondary).
        Can be overridden on the machine in <dataDir>/env/stand-os.conf (PROFILE=...).
      '';
    };
    standId = lib.mkOption {
      type = lib.types.str;
      default = "stand-a";
      description = "STAND_ID used for the capture folder (overridable in stand-os.conf).";
    };
    dataDir = lib.mkOption {
      type = lib.types.path;
      default = "/var/lib/photostand";
      description = "Persistent data partition (STAND-DATA): env, captures, docker data-root.";
    };
    separateDataPartition = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether dataDir is mounted from a dedicated STAND-DATA partition.
        Set to false for dual-boot / 2-partition installs where dataDir lives on '/'.
      '';
    };
    sshAuthorizedKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "SSH public keys allowed to log in as 'stand' (password login is disabled).";
    };
    hashedPassword = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Optional hashed password (mkpasswd -m sha-512) for the local 'stand' user.
        When null, 'stand' has an empty local console password (for Ctrl+Alt+F2 rescue),
        while LightDM runs greeterless (autologin) and SSH remains strictly key-only.
      '';
    };
  };

  config = {
    system.stateVersion = "25.11";
    nixpkgs.config.allowUnfree = true;

    # --- Locale / keyboard ---------------------------------------------------
    i18n.defaultLocale = "fr_FR.UTF-8";
    console.keyMap = "fr";
    time.timeZone = "Europe/Paris";
    services.xserver.xkb = {
      layout = "fr";
      variant = "";
    };

    # --- Network -------------------------------------------------------------
    networking.hostName = lib.mkDefault "photostand";
    networking.networkmanager = {
      enable = true;
      wifi.powersave = false;
    };
    services.avahi = {
      enable = true;
      nssmdns4 = true;
      settings.publish = {
        "disable-publishing" = false;
        "publish-addresses" = true;
      };
    };
    services.openssh = {
      enable = true;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };

    # --- Users ---------------------------------------------------------------
    users.groups.plugdev = { };
    users.users.stand = {
      isNormalUser = true;
      uid = 1000; # must match PUID/PGID written in .env
      description = "Photo Stand operator";
      extraGroups = [ "wheel" "docker" "kvm" "plugdev" "video" "networkmanager" ];
      openssh.authorizedKeys.keys = cfg.sshAuthorizedKeys;
    } // (if cfg.hashedPassword != null then {
      hashedPassword = cfg.hashedPassword;
    } else {
      # Empty local password for physical tty rescue (Ctrl+Alt+F2).
      # LightDM runs greeterless (autologin) and SSH rejects all password auth.
      initialHashedPassword = "";
    });
    # Kiosk: autologin only, no local password; maintenance through sudo without prompt.
    security.sudo.wheelNeedsPassword = false;

    # --- Packages ------------------------------------------------------------
    environment.systemPackages = with pkgs; [
      gphoto2
      usbutils
      pciutils
      smartmontools
      feh
      inotify-tools
      jq
      curl
      zstd
      git
      vim
      htop
      rsync
      iw
    ];

    # --- USB: cameras (PTP) and DX100 printer accessible to plugdev -----------
    services.udev.extraRules = ''
      # PTP / still-image class cameras (usually claimed by gvfs on desktops; not installed here)
      SUBSYSTEM=="usb", ENV{ID_USB_INTERFACES}=="*:060101:*", GROUP="plugdev", MODE="0664", TAG+="uaccess", ATTR{power/control}="on"
      # Fujifilm DX100 printer (passed through to the print-vm)
      SUBSYSTEM=="usb", ATTR{idVendor}=="04cb", ATTR{idProduct}=="5007", GROUP="plugdev", MODE="0664"
    '';

    # --- Kernel: latest mainline (7.3+, required for MediaTek MT7902 Wi-Fi) ---
    boot.kernelPackages = pkgs.linuxPackages_latest;
    boot.kernelModules = [ "kvm-intel" "kvm-amd" "tun" ];
    boot.kernelParams = [
      # Prevent USB runtime PM from suspending tethered cameras / parent hubs
      "usbcore.autosuspend=-1"
      # Larger usbfs DMA buffer (default 16 MiB) for USB 3 burst transfers
      "usbcore.usbfs_memory_mb=256"
      # Disable USB 3 Link Power Management (U1/U2) on Canon EOS R6 / R6 Mark II
      # and VIA Labs VL822 10G hub (2109:0822)
      "usbcore.quirks=04a9:330b:k,04a9:32f5:k,2109:0822:k"
      # Wi-Fi regulatory domain (France) for full 2.4/5 GHz channel support
      "cfg80211.ieee80211_regdom=FR"
    ];
    boot.extraModulePackages = [ ];
    hardware.enableRedistributableFirmware = true;
    # Stand uses ext4/vfat only; disable ZFS (pulled in by installation-cd-base.nix)
    # so linuxPackages_latest (7.3+) evaluates cleanly for all ISO/netboot targets.
    boot.supportedFilesystems.zfs = lib.mkForce false;
    boot.zfs.forceImportRoot = false;

    # Disable sleep: the stand must stay awake.
    systemd.targets = {
      sleep.enable = false;
      suspend.enable = false;
      hibernate.enable = false;
      "hybrid-sleep".enable = false;
    };

    nix.settings = {
      experimental-features = [ "nix-command" "flakes" ];
      auto-optimise-store = true;
    };
  };
}
