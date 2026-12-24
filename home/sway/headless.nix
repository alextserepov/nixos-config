{ config, pkgs, ... }:
{
  home.packages = with pkgs; [
    foot
    grim
    slurp
    wl-clipboard
  ];

  systemd.user.services.headless-sway = {
    Unit = {
      Description = "Headless Sway desktop";
      After = [ "ssh-agent.service" ];
    };
    Install.WantedBy = [ "default.target" ];
    Service = {
      Environment = [
        "WLR_BACKENDS=headless"
        "WLR_HEADLESS_OUTPUTS=1"
        "WLR_RENDERER=pixman"
        "LIBGL_ALWAYS_SOFTWARE=1"
        "XDG_SESSION_TYPE=wayland"
        "XDG_CURRENT_DESKTOP=sway"
      ];
      ExecStart = "${config.wayland.windowManager.sway.package}/bin/sway";
      Restart = "always";
      RestartSec = 3;
    };
  };

  # Home Manager imports WAYLAND_DISPLAY before starting sway-session.target.
  wayland.windowManager.sway.systemd.enable = true;
  systemd.user.services.wayvnc = {
    Unit = {
      Description = "Loopback VNC for Sway";
      PartOf = [ "sway-session.target" ];
      After = [ "sway-session.target" ];
    };
    Install.WantedBy = [ "sway-session.target" ];
    Service = {
      ExecStart = "${pkgs.wayvnc}/bin/wayvnc -C /dev/null 127.0.0.1:5900";
      Restart = "on-failure";
      RestartSec = 3;
    };
  };
}
