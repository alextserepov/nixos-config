{ lib, pkgs, cloudWork, nixosConfig, ... }:

let
  sway = nixosConfig.programs.sway.package;
  output = "HEADLESS-1";
  resolution = with cloudWork.resolution; "${toString width}x${toString height}";
  allowClientResize = cloudWork.resolution.allowClientResize;
  wayvncPackage = if allowClientResize then pkgs.wayvnc.override {
    neatvnc = pkgs.neatvnc.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./neatvnc-single-output-resize.patch ];
    });
  } else pkgs.wayvnc;
  wayvncOptions = [
    "--output=${output}"
    "--max-fps=${toString cloudWork.wayvnc.maxFps}"
  ] ++ lib.optional (!allowClientResize) "--disable-resizing";
  ready = pkgs.writeShellScript "cloud-work-sway-ready" ''
    set -eu
    for attempt in {1..50}; do
      if [[ -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ]] &&
          ${sway}/bin/swaymsg -rt get_outputs |
          ${pkgs.jq}/bin/jq -e 'any(.[]; .name == "${output}" and .active and .power)' >/dev/null; then
        printf '%s\n' "$WAYLAND_DISPLAY" > "$XDG_RUNTIME_DIR/cloud-work-sway/display"
        exec ${pkgs.systemd}/bin/systemd-notify --ready
      fi
      sleep 0.2
    done
    echo "Sway output ${output} did not become ready" >&2
    exit 1
  '';
  vncConfig = pkgs.writeText "cloud-work-wayvnc.ini" ''
    enable_auth=false
    xkb_layout=fi,ru
    xkb_variant=nodeadkeys,
    xkb_options=grp:alt_shift_toggle
  '';
  wayvnc = pkgs.writeShellScript "cloud-work-wayvnc" ''
    set -eu
    export WAYLAND_DISPLAY
    read -r WAYLAND_DISPLAY < "$XDG_RUNTIME_DIR/cloud-work-sway/display"
    test -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"
    exec ${wayvncPackage}/bin/wayvnc --config=${vncConfig} ${lib.escapeShellArgs wayvncOptions} \
      --socket="$XDG_RUNTIME_DIR/cloud-work-sway/wayvncctl" 127.0.0.1 5900
  '';
in
{
  workstation.sway.wiredInterface = cloudWork.network.interface;

  wayland.windowManager.sway = {
    package = sway;
    xwayland = true;
    config.output.${output} = {
      mode = resolution;
      power = "on";
      # Paint an empty workspace before any applications are launched.
      bg = "#181818 solid_color";
    };
    config.startup = lib.mkBefore [ { command = "${ready}"; } ];
    systemd = {
      enable = true;
      dbusImplementation = nixosConfig.services.dbus.implementation;
      # The compositor unit stops the target on exit, including on crashes.
      extraCommands = [ "systemctl --user start sway-session.target" ];
    };
  };

  systemd.user.services = {
    cloud-work-sway = {
      Unit = {
        Description = "Headless Sway workstation";
        Wants = [ "cloud-work-wayvnc.service" ];
      };
      Service = {
        Type = "notify";
        NotifyAccess = "all";
        TimeoutStartSec = "20s";
        RuntimeDirectory = "cloud-work-sway";
        RuntimeDirectoryMode = "0700";
        Environment = [
          "WLR_BACKENDS=headless"
          "WLR_HEADLESS_OUTPUTS=1"
          "WLR_LIBINPUT_NO_DEVICES=1"
          "WLR_RENDERER=pixman"
          "LIBGL_ALWAYS_SOFTWARE=1"
          "XDG_CURRENT_DESKTOP=sway"
          "XDG_SESSION_TYPE=wayland"
        ];
        ExecStart = "${sway}/bin/sway --config %h/.config/sway/config";
        ExecStopPost = "${pkgs.systemd}/bin/systemctl --user stop sway-session.target";
        Restart = "always";
        RestartSec = "3s";
      };
      Install.WantedBy = [ "default.target" ];
    };

    cloud-work-wayvnc = {
      Unit = {
        Description = "SSH-tunneled WayVNC for the headless Sway workstation";
        After = [ "cloud-work-sway.service" ];
        BindsTo = [ "cloud-work-sway.service" ];
        PartOf = [ "cloud-work-sway.service" ];
      };
      Service = {
        ExecStart = "${wayvnc}";
        Restart = "always";
        RestartSec = "3s";
      };
    };
  };

  home.packages = [ wayvncPackage pkgs.wev ];
}
