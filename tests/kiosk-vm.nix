{ pkgs, lib, inputs, self }:

pkgs.testers.runNixOSTest {
  name = "stand-os-kiosk-vm";
  node.pkgsReadOnly = false;

  nodes = {
    # 1. Installed stand: direct greeterless LightDM autologin -> i3
    installed = { ... }: {
      imports = [ ../modules ];
      _module.args = {
        inherit inputs self;
        standMonorepo = inputs.stand-monorepo;
      };
      networking.hostName = lib.mkForce "installed";
      # Skip Docker image pull/build in offline QEMU sandbox
      systemd.services.photostand.enable = lib.mkForce false;
      virtualisation.memorySize = 2048;
    };

    # 2. Live media (default menu mode): tty1 menu without LightDM hijacking tty1,
    #    then clean transition to photostand-live.target with profile override.
    live = { ... }: {
      imports = [
        ../modules
        ../modules/live-media.nix
      ];
      _module.args = {
        inherit inputs self;
        standMonorepo = inputs.stand-monorepo;
      };
      networking.hostName = lib.mkForce "live";
      # Test stand-prepare without invoking docker compose online
      systemd.services.photostand.serviceConfig.ExecStart = lib.mkForce "${pkgs.coreutils}/bin/true";
      systemd.services.photostand.serviceConfig.ExecStartPre = lib.mkForce [
        "${(import ../scripts.nix { inherit pkgs lib; }).stand-prepare}/bin/stand-prepare"
      ];
      virtualisation.memorySize = 2048;
    };
  };

  testScript = ''
    start_all()

    # --- Installed node: greeterless kiosk autologin + recovery ---
    installed.wait_for_unit("graphical.target")
    installed.wait_for_unit("photostand-latest.service")
    installed.wait_for_file("/run/photostand/latest.jpg")
    installed.wait_until_succeeds("pgrep -u stand -x i3")
    # Greeter must NEVER be running
    installed.fail("pgrep -f lightdm-gtk-greeter")

    # Verify killing i3 restarts the kiosk session cleanly without a password prompt
    installed.succeed("pkill -u stand -x i3")
    installed.wait_until_succeeds("pgrep -u stand -x i3")
    installed.fail("pgrep -f lightdm-gtk-greeter")

    # --- Live node: tty1 boot menu first, NO LightDM hijacking tty1 ---
    live.wait_for_unit("multi-user.target")
    live.wait_for_unit("photostand-boot-menu.service")
    live.succeed("test \"$(systemctl is-active display-manager.service || true)\" = inactive")
    live.succeed("test -e /run/photostand-live")
    live.succeed("test -d /opt/stand-os-inputs/nixpkgs")

    # Simulate operator choosing Live Secondary in menu -> starts photostand-live.target
    live.succeed("printf 'COMPOSE_PROFILES=secondary\nSTAND_ID=stand-b\n' >/run/photostand-live.conf")
    live.succeed("systemctl start photostand-live.target")
    live.wait_for_unit("photostand.service")
    live.wait_for_unit("photostand-latest.service")
    live.wait_until_succeeds("pgrep -u stand -x i3")
    live.fail("pgrep -f lightdm-gtk-greeter")
    # boot-menu must have stopped cleanly when display-manager took vt1
    live.succeed("test \"$(systemctl is-active photostand-boot-menu.service || true)\" = inactive")
    # Verify effective profile & stand-id were applied by stand-prepare
    live.succeed("grep -qx 'COMPOSE_PROFILES=secondary' /run/photostand-effective.env")
    live.succeed("grep -qx 'STAND_ID=stand-b' /run/photostand-effective.env")
    live.succeed("test -d /var/lib/photostand/capture/stand-b/watch")
    live.succeed("test -L /var/lib/photostand/runtime/infra/volumes/capture")
  '';
}
