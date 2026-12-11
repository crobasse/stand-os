{ pkgs, lib }:

# Every script lives in scripts/*.sh (shellcheck-able standalone) and is wrapped
# with writeShellApplication (set -euo pipefail + shellcheck at build time).
let
  body = file: lib.removePrefix "#!/usr/bin/env bash\n" (builtins.readFile file);

  mk = name: runtimeInputs: pkgs.writeShellApplication {
    inherit name runtimeInputs;
    text = body (./scripts + "/${name}.sh");
  };
in
{
  stand-provision = mk "stand-provision" (with pkgs; [
    bashInteractive coreutils util-linux gnugrep gawk gnused findutils curl
    e2fsprogs dosfstools gptfdisk parted nix nixos-install-tools git systemd
    zstd networkmanager
  ]);

  stand-preload-images = mk "stand-preload-images" (with pkgs; [
    coreutils util-linux gnugrep gawk gnused curl zstd docker
  ]);

  stand-prepare = mk "stand-prepare" (with pkgs; [
    bash coreutils gnugrep gawk gnused rsync openssl findutils
  ]);

  stand-latest-photo = mk "stand-latest-photo" (with pkgs; [
    coreutils curl jq imagemagick
  ]);

  stand-launch-frontend = mk "stand-launch-frontend" (with pkgs; [
    coreutils curl chromium procps
  ]);

  stand-layout = mk "stand-layout" (with pkgs; [
    coreutils gawk gnugrep xrandr i3 feh procps
  ]);

  stand-toggle-preview = mk "stand-toggle-preview" (with pkgs; [
    coreutils gawk gnugrep xrandr i3 feh procps
  ]);

  stand-status-bar = mk "stand-status-bar" (with pkgs; [
    coreutils gawk gnugrep iproute2 docker
  ]);

  stand-live-data = mk "stand-live-data" (with pkgs; [
    coreutils util-linux
  ]);

  stand-tether = mk "stand-tether" (with pkgs; [
    coreutils gnugrep gnused gphoto2
  ]);
}
