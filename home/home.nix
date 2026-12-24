{ headless, lib, pkgs, ... }:

{
  home.username = "alextserepov";
  home.homeDirectory = "/home/alextserepov";
  home.file."Pictures/wallpapers/.keep".text =  "";

  imports = lib.optional (!headless) ./hyprland ++ [
    ./sway
    ./theme.nix
  ];

  home.stateVersion = if headless then "26.11" else "25.11";

  wayland.windowManager.hyprland.settings.monitor = lib.mkIf (!headless) [
    "DP-5,1920x1080@60,0x0,1"
    "eDP-1,preferred,1920x0,1"
  ];


  home.packages = with pkgs; [
    ripgrep
    fd
    jq
    tree
    google-chrome
    (if headless then gcr_4 else gcr)
    slack
    hcloud
    polkit_gnome
  ] ++ lib.optional (!headless) pavucontrol ++ [
    gnome-calendar
  ] ++ lib.optionals (!headless) [
    wlogout
    networkmanagerapplet
  ] ++ [
    chromium
    gtk4.dev
    codex
    openssl
    openfortivpn
    neomutt
    pass
    gnupg
    (if headless then pinentry-gnome3 else pinentry-gtk2)
  ] ++ lib.optionals (!headless) [
    swww
    alsa-utils
  ];

  programs.qutebrowser = {
    enable = true;
    searchEngines = {
      DEFAULT = "https://google.com/search?query={}";
      nw = "https://nixos.org/packages?query={}";
    };
  };

  xdg.configFile."qutebrowser/config.py" = lib.mkIf (!headless) { force = true; };

  programs.neovim = {
    enable = true;
    viAlias = true;
    vimAlias = true;
  };

  programs.bash = {
    enable = true;
    bashrcExtra = ''
      export HISTCONTROL=ignoredups
      export HISTSIZE=10000
    '';
  };

  home.sessionVariables = {
    EDITOR = "nvim";
    PINENTRY_PROGRAM="$(command -v pinentry)";
  };

  programs.bash = {
    shellAliases = {
      editor = "nvim";
    };
    profileExtra = ''
      if command -v systemctl >/dev/null; then
      eval "$(systemctl --user show-environment | sed -n 's/^SSH_AUTH_SOCK=//p' | sed 's/^/export SSH_AUTH_SOCK=/')"
    fi
    '';
  };

  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "inode/directory" = "thunar.desktop";
    };
  };

  xdg.configFile."mimeapps.list".force = true;
  xdg.dataFile."applications/mimeapps.list".force = true;

  programs.kitty = {
    enable = false;

    settings = {
      scrollback_lines = 10000;
      font_size=14;
#      background_opacity = 0.6;
    };

    extraConfig = ''

      map ctrl+shift+j scroll_line_down
      map ctrl+shift+k scroll_line_up
      map ctrl+shift+u scroll_page_up
      map ctrl+shift+d scroll_page_down

      map ctrl+shift+c copy_to_clipboard
      map ctrl+shift+v paste_from_clipboard

    '';
  };
  
  programs.git = {
    enable = true;
    settings = {
      User = {
        name = "Aleksandr Tserepov-Savolainen";
	email = "aleksandr.tserepov-savolainen@unikie.com";
      };
      core.editor = "emacs -nw";
    };
  };

  programs.emacs = {
    enable = true;
    extraPackages = epkgs: with epkgs; [
      magit
      use-package
      eglot
      company
      flycheck
      nix-mode
    ];
    extraConfig = ''
      (load-theme 'wheatgrass t)
    '';
  };

  services.ssh-agent = {
    enable = true;
    socket = "ssh-agent";
  } // lib.optionalAttrs (!headless) { enableBashIntegration = true; };
  
  programs.direnv.enable = true;
  programs.direnv.nix-direnv.enable = true;

  programs.home-manager.enable = true;

  services.gnome-keyring = {
    enable = true;
    components = [ "secrets" "pkcs11" ];
  };

  systemd.user.services.polkit-gnome-agent = {
    Unit = {
      Description = "Polkit GNOME Authentication Agent";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
      Restart = "on-failure";
    };
    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };
  systemd.user.services.ssh-agent.Service = {
    ExecStartPost = [
      ''${pkgs.systemd}/bin/systemctl --user set-environment SSH_AUTH_SOCK=%t/ssh-agent''
    ];
  };

}
