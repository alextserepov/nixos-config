{
  description = "Private instance configuration for cloud-work";
  inputs.workstation.url = "github:alextserepov/nixos-config";

  outputs = { workstation, ... }: {
    nixosConfigurations.cloud-work =
      workstation.nixosConfigurations.cloud-work.extendModules {
        modules = [
          ./instance.nix
          ./hardware-configuration.nix
        ];
      };
  };
}
