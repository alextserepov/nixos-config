{ config, lib, ... }:

let
  cfg = config.cloudWork.storage;
  uefi = cfg.bootMode == "uefi";
in
{
  options.cloudWork.storage = {
    disk = lib.mkOption {
      type = lib.types.strMatching "/dev/[a-zA-Z0-9_./:+-]+";
      description = "Explicit path to the whole installation disk, preferably under /dev/disk/by-id.";
    };
    bootMode = lib.mkOption {
      type = lib.types.enum [ "bios" "uefi" ];
      description = "Firmware mode observed on the VPS when booting the ISO.";
    };
  };

  config = {
    boot.loader = {
      systemd-boot = lib.mkIf uefi {
        enable = true;
        configurationLimit = 5;
      };
      # Install the removable EFI loader path, usable without writable EFI variables.
      efi.canTouchEfiVariables = false;
      grub = lib.mkIf (!uefi) {
        enable = true;
        configurationLimit = 5;
      };
    };

    disko.devices.disk.system = {
      type = "disk";
      device = cfg.disk;
      content = {
        type = "gpt";
        partitions = {
          ESP = lib.mkIf uefi {
            priority = 1;
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          BIOS = lib.mkIf (!uefi) {
            priority = 1;
            size = "1M";
            type = "EF02";
          };
          root = {
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
            };
          };
        };
      };
    };
  };
}
