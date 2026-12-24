{
  cloudWork = {
    # Example values. Enter the interface and allocation shown by Advin.
    network = {
      interface = "ens18";
      primary = {
        address = "192.0.2.10";
        prefixLength = 24;
        gateway = "192.0.2.1";
      };
      dns = [ "1.1.1.1" "9.9.9.9" ];
      # Keep null until the separately rented address is attached in Advin.
      floating = null;
      # floating = {
      #   address = "198.51.100.10";
      #   prefixLength = 32;
      #   gateway = "198.51.100.1";
      #   sourceRouting = true;
      # };
    };

    storage = {
      disk = "/dev/disk/by-id/REPLACE_WITH_WHOLE_DISK_ID";
      bootMode = "uefi"; # Set to "bios" if the ISO booted in BIOS mode.
    };

    sshPublicKeys = [
      # Paste the complete line from the dedicated client's public key file.
    ];

    resolution = {
      width = 1440;
      height = 900;
      allowClientResize = false;
    };
    wayvnc.maxFps = 30;
    tailscale.enable = false;
  };
}
