{ config, lib, pkgs, ... }:

let
  s = import ../scripts.nix { inherit pkgs lib; };
in
{
  systemd.tmpfiles.rules = [
    "d /run/photostand 0755 stand users -"
  ];

  # Keeps /run/photostand/latest.jpg up to date (atomic rename) for the feh window.
  systemd.services.photostand-latest = {
    description = "Photo Stand latest photo viewer feed";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-tmpfiles-setup.service" ];
    environment = {
      LATEST_FILE = "/run/photostand/latest.jpg";
      API_URL = "http://localhost/api/photos?limit=1&quality=full";
      PLACEHOLDER_FONT = "${pkgs.dejavu_fonts}/share/fonts/truetype/DejaVuSans.ttf";
    };
    serviceConfig = {
      User = "stand";
      Group = "users";
      ExecStart = "${s.stand-latest-photo}/bin/stand-latest-photo";
      Restart = "always";
      RestartSec = 2;
    };
  };
}
