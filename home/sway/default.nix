{ config, pkgs, lib, ... }:

let
  wiredInterface = config.workstation.sway.wiredInterface;
  laptop = wiredInterface == null;
in
{
  options.workstation.sway.wiredInterface = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    description = "Wired uplink used for the status bar on a headless workstation.";
  };

  config = {
    xdg.configFile = lib.mkIf laptop {
      "networkmanager-dmenu/config.ini".text = ''
        [dmenu]
        dmenu_command = ${pkgs.wofi}/bin/wofi --dmenu --insensitive
        list_saved = True
        highlight = True
        prompt = Networks

        [dmenu_passphrase]
        obscure = True
      '';
    };

    home.packages = with pkgs; [
      cosmic-term
      wofi
    ] ++ lib.optionals laptop [
      networkmanager_dmenu
      hyprlock
      wlogout
    ];

    wayland.windowManager.sway = {
      enable = true;

      config = {
        modifier = "Mod4";
        terminal = "cosmic-term";
        menu = "wofi --show drun";

        startup = [
          { command = "${pkgs.autotiling-rs}/bin/autotiling-rs"; }
        ] ++ lib.optional laptop { command = "bindpeek"; };

        keybindings = lib.mkOptionDefault ({
          "Mod4+q" = "kill";
          "Mod4+space" = "layout toggle all";
          "Mod4+e" = "exec thunar";

          # Print Screen → select area → copy screenshot to clipboard
          "Print" = "exec ${pkgs.writeShellScript "sway-screenshot" ''
            ${pkgs.grim}/bin/grim -g "$(${pkgs.slurp}/bin/slurp)" - |
              ${pkgs.wl-clipboard}/bin/wl-copy --type image/png
          ''}";

          "XF86AudioRaiseVolume" = "exec swayosd-client --output-volume raise --max-volume 100";
          "XF86AudioLowerVolume" = "exec swayosd-client --output-volume lower";
          "XF86AudioMute" = "exec swayosd-client --output-volume mute-toggle";
          "XF86AudioMicMute" = "exec swayosd-client --input-volume mute-toggle";
          "Mod4+Shift+v" = "exec pavucontrol";
        } // lib.optionalAttrs laptop {
          "Mod4+w" = "exec hyprlock";
          "Mod4+Escape" = "exec wlogout";
          "Mod4+n" = "exec networkmanager_dmenu";
        });

        input."type:keyboard" = {
          xkb_layout = "fi,ru";
          xkb_variant = "nodeadkeys,";
          xkb_options = "grp:alt_shift_toggle";
        };
      };
    };

    services.swayosd.enable = true;

    # Swaybar uses i3status. Declare precisely what appears on the bar.
    programs.i3status = {
      enable = true;
      enableDefault = false;
      general = {
        interval = 10;
        colors = true;
        color_good = "#c4c4c4";
        color_degraded = "#e5c07b";
        color_bad = "#e06c75";
      };

      modules = {
        "disk /" = {
          position = 3;
          settings.format = "Disk: %avail";
        };

        "tztime local" = {
          position = 4;
          settings.format = "%Y-%m-%d %H:%M";
        };
      } // (if laptop then {
        "wireless _first_" = {
          position = 1;
          settings = {
            format_up = "WiFi: %essid %quality";
            format_down = "WiFi: disconnected";
            format_quality = "%d%s";
          };
        };

        "battery all" = {
          position = 2;
          settings = {
            format = "Battery: %percentage";
            format_percentage = "%.0f%s";
            threshold_type = "percentage";
            low_treshold = 20;
          };
        };
      } else {
        cpu_usage = {
          position = 1;
          settings.format = "CPU: %usage";
        };
        memory = {
          position = 2;
          settings.format = "RAM: %used / %total";
        };
        "ethernet ${wiredInterface}" = {
          position = 5;
          settings = {
            format_up = "LAN: %ip";
            format_down = "LAN: down";
          };
        };
      });
    };
  };
}
