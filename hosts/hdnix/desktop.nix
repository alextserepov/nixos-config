{ pkgs, ... }:
{
  programs.sway = {
    enable = true;
    wrapperFeatures.gtk = true;
  };
  programs.thunar.enable = true;
  programs.xfconf.enable = true;
  services.gvfs.enable = true;
  hardware.graphics.enable = true;
  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    noto-fonts
    noto-fonts-color-emoji
  ];

  home-manager.users.alextserepov = {
    imports = [ ../../home/sway/headless.nix ];
    wayland.windowManager.sway.config.output.HEADLESS-1.mode = "1920x1080";
  };
}
