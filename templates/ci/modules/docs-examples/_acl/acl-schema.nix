{ lib, den, ... }:
let
  inherit (lib) mkOption types;
  groupNames = mkOption {
    type = types.listOf types.str;
    default = [ ];
  };

  environmentType = den.lib.schema.mkInstanceType {
    strict = den.schema.environment.isStrict;
    extraModules = [
      (
        { name, config, ... }:
        {
          config._module.args.environment = config;
          options = {
            domain = mkOption { type = types.str; };
            timezone = mkOption {
              type = types.str;
              default = "UTC";
            };
            system-access-groups = groupNames;
          };
        }
      )
    ];
  } den.schema.environment;

  groupType = types.submodule {
    options = {
      description = mkOption {
        type = types.str;
        default = "";
      };
      labels = groupNames;
      members = groupNames;
    };
  };

  # Mirrors den's own user entity shape so batteries such as define-user
  # find userName, classes and aspect.
  userType = den.lib.schema.mkInstanceType {
    strict = den.schema.user.isStrict;
    extraModules = [
      (
        { name, config, ... }:
        {
          config._module.args.user = config;
          options = {
            userName = mkOption {
              type = types.str;
              default = name;
            };
            classes = mkOption {
              type = types.listOf types.str;
              default = [ "homeManager" ];
            };
            aspect = mkOption {
              type = types.raw;
              default = den.aspects.${name} or { };
            };
            groups = groupNames;
          };
        }
      )
    ];
  } den.schema.user;
in
{
  options.acl = {
    environments = mkOption {
      type = types.attrsOf environmentType;
      default = { };
    };
    groups = mkOption {
      type = types.attrsOf groupType;
      default = { };
    };
    users = mkOption {
      type = types.attrsOf userType;
      default = { };
    };
  };

  config = {
    den.schema.environment.isEntity = true;
    den.schema.user.isEntity = true;
    den.schema.host.imports = [
      {
        options.environment = mkOption { type = types.str; };
        options.system-access-groups = groupNames;
      }
    ];
  };
}
