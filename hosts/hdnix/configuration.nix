{
  config,
  lib,
  pkgs,
  ...
}:
let
  platform = ./platform.nix;
  swapFs =
    config.fileSystems."/var/lib".fsType
      or (config.fileSystems."/var".fsType or (config.fileSystems."/".fsType or ""));
in
{
  imports = [ ./desktop.nix ] ++ lib.optional (builtins.pathExists platform) platform;

  networking.hostName = "hdnix";
  system.stateVersion = lib.mkDefault "26.05";
  i18n.defaultLocale = "en_US.UTF-8";
  users.users.alextserepov = {
    extraGroups = [ "kvm" ];
    linger = true;
  };
  services.openssh.settings.PermitRootLogin = lib.mkForce "no";

  boot.kernelModules = [ "kvm-amd" ];
  swapDevices =
    lib.mkIf
      (builtins.elem swapFs [
        "ext4"
        "xfs"
      ])
      [
        {
          device = "/var/lib/hdnix.swap";
          size = 16384;
        }
      ];
  nix = {
    settings = {
      max-jobs = 3;
      cores = 4;
      auto-optimise-store = true;
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
  };
  systemd.services.nix-daemon.serviceConfig.CPUWeight = 50;
  environment.systemPackages = with pkgs; [
    tmux
    htop
    sysstat
    ncdu
    rsync
    cargo
    rustc
    gcc
    pkg-config
    qemu_kvm
    (writeShellApplication {
      name = "hdnix-check";
      runtimeInputs = [
        python3
        qemu_kvm
        procps
        coreutils
        gnugrep
      ];
      text = builtins.readFile ../../scripts/cloudsat/check.sh;
    })
  ];
}
