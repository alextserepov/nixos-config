bindpeek:
{ pkgs, ... }:

{
  imports = [ bindpeek.nixosModules.default ];

  programs.bindpeek = {
    enable = true;
    package = bindpeek.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        substituteInPlace src/LayerPlacement.cpp \
          --replace-fail \
          'window->setWantsToBeOnActiveScreen(true);' \
          'window->setScreenConfiguration(LayerShellQt::Window::ScreenFromCompositor);'
      '';
    });
  };
}
