{ config, lib, pkgs, ... }:

let
  cfg = config.stand;
  s = import ../scripts.nix { inherit pkgs lib; };

  waitPage = pkgs.writeText "stand-wait.html" ''
    <!doctype html><meta charset="utf-8"><title>Photo Stand</title>
    <body style="margin:0;background:#111;color:#eee;font-family:sans-serif;display:flex;align-items:center;justify-content:center;height:100vh">
    <div style="text-align:center"><h1>Photo Stand &mdash; Association &Eacute;ph&eacute;m&egrave;re</h1>
    <p>D&eacute;marrage des services&hellip;</p></div>
    <script>
      const poll = () => fetch("http://localhost/health", { mode: "no-cors" })
        .then(() => { location.href = "http://localhost/"; })
        .catch(() => setTimeout(poll, 2000));
      poll();
    </script>
  '';

  i3Config = pkgs.writeText "stand-i3.conf" ''
    set $mod Mod4
    font pango:monospace 9
    floating_modifier $mod
    default_border none
    default_floating_border none
    hide_edge_borders both
    focus_follows_mouse no

    # Operator shortcuts
    bindsym $mod+Return exec ${pkgs.alacritty}/bin/alacritty
    bindsym $mod+d exec --no-startup-id ${pkgs.rofi}/bin/rofi -show drun
    bindsym $mod+Shift+m exec ${pkgs.alacritty}/bin/alacritty -e sudo stand-provision menu
    bindsym $mod+Shift+w exec ${pkgs.alacritty}/bin/alacritty -e ${pkgs.networkmanager}/bin/nmtui
    bindsym $mod+Shift+t exec sudo systemctl restart photostand-tether
    bindsym $mod+Shift+f exec ${s.stand-launch-frontend}/bin/stand-launch-frontend --restart
    bindsym $mod+Shift+p exec --no-startup-id ${s.stand-toggle-preview}/bin/stand-toggle-preview
    bindsym $mod+f fullscreen toggle
    bindsym $mod+Shift+q kill

    # Focus & move windows
    bindsym $mod+Left focus left
    bindsym $mod+Down focus down
    bindsym $mod+Up focus up
    bindsym $mod+Right focus right
    bindsym $mod+Shift+Left move left
    bindsym $mod+Shift+Down move down
    bindsym $mod+Shift+Up move up
    bindsym $mod+Shift+Right move right

    # Splits, layouts & floating
    bindsym $mod+h split h
    bindsym $mod+v split v
    bindsym $mod+s layout stacking
    bindsym $mod+w layout tabbed
    bindsym $mod+e layout toggle split
    bindsym $mod+Shift+space floating toggle
    bindsym $mod+space focus mode_toggle

    # Workspaces (bindcode 10..19 = top number row on both AZERTY and QWERTY)
    set $ws1 "1"
    set $ws2 "2"
    set $ws3 "3"
    set $ws4 "4"
    set $ws5 "5"
    set $ws6 "6"
    set $ws7 "7"
    set $ws8 "8"
    set $ws9 "9"
    set $ws10 "10"

    bindcode $mod+10 workspace number $ws1
    bindcode $mod+11 workspace number $ws2
    bindcode $mod+12 workspace number $ws3
    bindcode $mod+13 workspace number $ws4
    bindcode $mod+14 workspace number $ws5
    bindcode $mod+15 workspace number $ws6
    bindcode $mod+16 workspace number $ws7
    bindcode $mod+17 workspace number $ws8
    bindcode $mod+18 workspace number $ws9
    bindcode $mod+19 workspace number $ws10

    bindcode $mod+Shift+10 move container to workspace number $ws1
    bindcode $mod+Shift+11 move container to workspace number $ws2
    bindcode $mod+Shift+12 move container to workspace number $ws3
    bindcode $mod+Shift+13 move container to workspace number $ws4
    bindcode $mod+Shift+14 move container to workspace number $ws5
    bindcode $mod+Shift+15 move container to workspace number $ws6
    bindcode $mod+Shift+16 move container to workspace number $ws7
    bindcode $mod+Shift+17 move container to workspace number $ws8
    bindcode $mod+Shift+18 move container to workspace number $ws9
    bindcode $mod+Shift+19 move container to workspace number $ws10

    # Reload / restart i3
    bindsym $mod+Shift+c reload
    bindsym $mod+Shift+r restart

    # Resize mode
    mode "resize" {
      bindsym Left resize shrink width 10 px or 10 ppt
      bindsym Down resize grow height 10 px or 10 ppt
      bindsym Up resize shrink height 10 px or 10 ppt
      bindsym Right resize grow width 10 px or 10 ppt
      bindsym Return mode "default"
      bindsym Escape mode "default"
      bindsym $mod+r mode "default"
    }
    bindsym $mod+r mode "resize"

    # Frontend always opens on workspace 1 (primary screen)
    assign [instance="etc_photostand_wait.html"] workspace number 1
    # Preview window (auto on 2+ screens, or toggled via Mod+Shift+p / stand-toggle-preview)
    assign [class="feh" title="PhotoStandLatest"] workspace number 2
    for_window [class="feh" title="PhotoStandLatest"] fullscreen enable

    exec_always --no-startup-id ${pkgs.xset}/bin/xset s off -dpms s noblank
    exec --no-startup-id ${pkgs.unclutter-xfixes}/bin/unclutter --timeout 3
    exec --no-startup-id ${pkgs.networkmanagerapplet}/bin/nm-applet
    exec --no-startup-id ${s.stand-launch-frontend}/bin/stand-launch-frontend
    exec --no-startup-id ${s.stand-layout}/bin/stand-layout

    bar {
      position bottom
      tray_output primary
      status_command ${s.stand-status-bar}/bin/stand-status-bar
    }
  '';
in
{
  services.xserver = {
    enable = true;
    windowManager.i3 = {
      enable = true;
      configFile = i3Config;
    };
    displayManager.lightdm = {
      enable = true;
      # Greeterless kiosk mode: never show a login screen asking for a password;
      # LightDM goes straight into i3 as 'stand' (and systemd restarts it on exit).
      greeter.enable = false;
    };
  };

  services.displayManager = {
    defaultSession = "none+i3";
    autoLogin = {
      enable = true;
      user = "stand";
    };
  };

  programs.nm-applet.enable = true;

  fonts.packages = [ pkgs.dejavu_fonts ];

  environment.etc."photostand/wait.html".source = waitPage;

  environment.systemPackages = [
    pkgs.alacritty
    pkgs.rofi
    s.stand-launch-frontend
    s.stand-layout
    s.stand-toggle-preview
    s.stand-status-bar
  ];
}
