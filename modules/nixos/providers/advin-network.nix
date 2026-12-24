{ config, lib, ... }:

let
  cfg = config.cloudWork.network;
  floating = cfg.floating;
  table = 100;
  octet = "([0-9]|[1-9][0-9]|1[0-9][0-9]|2[0-4][0-9]|25[0-5])";
  ipv4 = lib.types.strMatching "${octet}([.]${octet}){3}";
  addressing = {
    address = lib.mkOption {
      type = ipv4;
      description = "Static IPv4 address assigned by Advin.";
    };
    prefixLength = lib.mkOption {
      type = lib.types.ints.between 1 32;
      description = "CIDR prefix supplied for this address.";
    };
    gateway = lib.mkOption {
      type = ipv4;
      description = "IPv4 gateway supplied for this address.";
    };
  };
  cidr = ip: "${ip.address}/${toString ip.prefixLength}";
in
{
  options.cloudWork.network = {
    interface = lib.mkOption {
      type = lib.types.strMatching "[a-zA-Z0-9][a-zA-Z0-9_.-]{0,14}";
      description = "Name of the VPS uplink.";
    };
    primary = lib.mkOption {
      type = lib.types.submodule { options = addressing; };
      description = "Per-instance primary IPv4 configuration.";
    };
    dns = lib.mkOption {
      type = lib.types.nonEmptyListOf ipv4;
      description = "IPv4 DNS resolvers to use on the uplink.";
    };
    floating = lib.mkOption {
      type = lib.types.nullOr (lib.types.submodule {
        options = addressing // {
          sourceRouting = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Use the floating gateway for traffic sourced from the floating address.";
          };
        };
      });
      default = null;
      description = "Optional independently rented and attached secondary IPv4 configuration.";
    };
  };

  config = {
    assertions = [
      {
        assertion = floating == null || floating.address != cfg.primary.address;
        message = "Advin primary and floating IPv4 addresses must differ.";
      }
      {
        assertion = floating == null || floating.sourceRouting || floating.gateway == cfg.primary.gateway;
        message = "Enable source routing when the floating IPv4 uses a different gateway.";
      }
    ];

    networking = {
      useDHCP = false;
      useNetworkd = true;
    };
    services.resolved.enable = true;

    systemd.network.networks."10-advin" = {
      matchConfig.Name = cfg.interface;
      networkConfig = {
        DHCP = "no";
        IPv6AcceptRA = false;
      };
      dns = cfg.dns;
      addresses = [
        { Address = cidr cfg.primary; }
      ] ++ lib.optional (floating != null) {
        Address = cidr floating;
        # Keep the primary interface route and preferred source in the main table.
        AddPrefixRoute = false;
      };
      routes = [
        {
          Destination = "0.0.0.0/0";
          Gateway = cfg.primary.gateway;
          GatewayOnLink = true;
          PreferredSource = cfg.primary.address;
        }
      ] ++ lib.optionals (floating != null && floating.sourceRouting) [
        {
          Destination = "${floating.gateway}/32";
          Scope = "link";
          Table = table;
          PreferredSource = floating.address;
        }
        {
          Destination = "0.0.0.0/0";
          Gateway = floating.gateway;
          GatewayOnLink = true;
          PreferredSource = floating.address;
          Table = table;
        }
      ];
      routingPolicyRules = lib.optional (floating != null && floating.sourceRouting) {
        From = "${floating.address}/32";
        Table = table;
        Priority = 10000;
      };
    };
  };
}
