{ pkgs, ... }:

{
  home.packages = with pkgs; [
    ripgrep
    fd
    jq
    tree
    chromium
    codex
    openssl
  ];

  programs.neovim = {
    enable = true;
    viAlias = true;
    vimAlias = true;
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

  programs.git = {
    enable = true;
    settings.core.editor = "emacs -nw";
  };

  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };
}
