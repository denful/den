# The three Den attributes this fleet shares, each with the type every value
# must have. Den checks each value against it as the value is evaluated,
# reports the aspect and scope that emitted it, and fills in defaults.
{ lib, ... }:
let
  inherit (lib) mkOption types;
in
{
  den.attributes.servicePorts = {
    description = "Network ports a service listens on";
    type = types.submodule {
      options.service = mkOption { type = types.str; };
      options.port = mkOption { type = types.port; };
      options.protocol = mkOption {
        type = types.enum [
          "tcp"
          "udp"
        ];
        default = "tcp";
      };
    };
  };

  den.attributes.persist = {
    description = "Directories and files that survive a reboot";
    type = types.submodule {
      # null for system paths, a login name for paths under that user's home.
      options.user = mkOption {
        type = types.nullOr types.str;
        default = null;
      };
      options.directories = mkOption {
        type = types.listOf types.str;
        default = [ ];
      };
      options.files = mkOption {
        type = types.listOf types.str;
        default = [ ];
      };
    };
  };

  den.attributes.backupTargets = {
    description = "Named backup jobs and the paths each one saves";
    type = types.attrsOf (
      types.submodule {
        options.paths = mkOption { type = types.listOf types.str; };
        options.keepDaily = mkOption {
          type = types.ints.positive;
          default = 7;
        };
      }
    );
  };
}
