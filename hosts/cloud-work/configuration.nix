{ config, lib, pkgs, ... }:

let
  cfg = config.cloudWork;
  username = "alextserepov";
in
{
  imports = [
    ../../modules/nixos/sway-workstation.nix
    ../../modules/nixos/providers/advin-network.nix
    ./storage.nix
  ];

  options.cloudWork = {
    sshPublicKeys = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "(ssh-ed25519|sk-ssh-ed25519@openssh.com|ecdsa-sha2-nistp(256|384|521)|sk-ecdsa-sha2-nistp256@openssh.com|ssh-rsa) [A-Za-z0-9+/=]+( [^\n\r]*)?");
      default = [ ];
      description = "Public keys authorized for the cloud workstation administrator.";
    };
    resolution.width = lib.mkOption {
      type = lib.types.ints.positive;
      default = 1440;
      description = "Startup width of the virtual output in pixels.";
    };
    resolution.height = lib.mkOption {
      type = lib.types.ints.positive;
      default = 900;
      description = "Startup height of the virtual output in pixels.";
    };
    resolution.allowClientResize = lib.mkEnableOption "WayVNC client resizing of the virtual output";
    wayvnc.maxFps = lib.mkOption {
      type = lib.types.ints.between 1 60;
      default = 30;
      description = "Maximum frame rate for WayVNC capture.";
    };
    tailscale.enable = lib.mkEnableOption "Tailscale on the cloud workstation";
  };

  config = {
    assertions = [
      {
        assertion = cfg.sshPublicKeys != [ ];
        message = "Set cloudWork.sshPublicKeys in the instance flake before installing.";
      }
    ];

    networking.hostName = "cloud-work";
    system.stateVersion = "26.11";
    time.timeZone = "Europe/Helsinki";
    i18n.defaultLocale = "en_US.UTF-8";

    users.users.${username} = {
      isNormalUser = true;
      uid = 1000;
      linger = true;
      shell = pkgs.bashInteractive;
      extraGroups = [ "wheel" "kvm" ];
      openssh.authorizedKeys.keys = cfg.sshPublicKeys;
    };
    # On a fresh disk the user manager must see the Home Manager unit links
    # on its first start, even when logind starts it before anyone logs in.
    systemd.services."user@${toString config.users.users.${username}.uid}" = {
      overrideStrategy = "asDropin";
      after = [ "home-manager-${username}.service" ];
      wants = [ "home-manager-${username}.service" ];
      restartIfChanged = false;
    };
    # An administrator can bootstrap with just an SSH key. Console login uses
    # a local password set interactively during installation.
    security.sudo.wheelNeedsPassword = false;

    services.openssh = {
      enable = true;
      openFirewall = true;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
        AllowUsers = [ username ];
        AllowAgentForwarding = false;
        AllowTcpForwarding = "local";
        PermitOpen = "127.0.0.1:5900";
        X11Forwarding = false;
      };
    };

    networking.firewall.enable = true;
    services.tailscale = {
      inherit (cfg.tailscale) enable;
      openFirewall = false;
    };

    nixpkgs.config.allowUnfree = true;
    nix.settings = {
      experimental-features = [ "nix-command" "flakes" ];
      auto-optimise-store = true;
      # Leave CPU for the desktop and guest VMs during source builds.
      max-jobs = 2;
      cores = 2;
    };
    nix.gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };

    boot.kernelModules = [ "kvm-amd" ];
    zramSwap = {
      enable = true;
      memoryPercent = 25;
    };
    boot.kernel.sysctl."vm.swappiness" = 20;

    hardware.graphics.enable = true;
    programs.sway = {
      xwayland.enable = true;
      extraPackages = [ ];
    };
    xdg.portal = {
      enable = true;
      wlr.enable = true;
      extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
    };

    services.pipewire = {
      enable = true;
      pulse.enable = true;
    };

    environment.systemPackages = with pkgs; [
      vscode gh
      git curl wget age sops
      htop btop sysstat iotop ethtool lsof pciutils
      qemu_kvm
      grim slurp wl-clipboard
    ];

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      extraSpecialArgs = { cloudWork = cfg; };
      users.${username} = {
        imports = [
          ../../home/development.nix
          ../../home/sway
          ../../home/theme.nix
          ./desktop.nix
        ];
        home = {
          inherit username;
          homeDirectory = "/home/${username}";
          stateVersion = "26.11";
          sessionVariables.EDITOR = "nvim";
          packages = [ pkgs.pavucontrol ];
        };
        programs.bash.enable = true;
        services.ssh-agent.enable = true;
        xdg.mimeApps = {
          enable = true;
          defaultApplications."inode/directory" = "thunar.desktop";
        };
      };
    };
  };
}
