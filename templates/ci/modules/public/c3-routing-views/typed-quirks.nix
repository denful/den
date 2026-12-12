# A quirk may declare the type of its values. A value that doesn't fit fails
# where it was emitted, naming the aspect and scope; one that fits reaches its
# readers with the type's defaults. Untyped quirks are unchanged.
{ denTest, lib, ... }:
let
  inherit (lib) mkOption types;
  homeType = types.submodule {
    options.login = mkOption { type = types.str; };
    options.directories = mkOption {
      type = types.listOf types.str;
      default = [ ];
    };
  };
  # The user's quirk `homeDirs` exposed to the host, which reads it.
  fleet =
    {
      den,
      value,
      stages ? pipe: [ pipe.expose ],
      typed ? true,
    }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.quirks.homeDirs = {
        description = "per-user home settings";
      }
      // lib.optionalAttrs typed { type = homeType; };
      den.policies.ex =
        { user, ... }: [ (den.lib.policy.pipe.from "homeDirs" (stages den.lib.policy.pipe)) ];
      den.schema.user.includes = [ den.policies.ex ];
      den.aspects.tux.homeDirs = value;
      den.aspects.igloo.nixos =
        { homeDirs, ... }:
        {
          options.hostSees = mkOption { type = types.raw; };
          config.hostSees = homeDirs;
        };
    };
  cell =
    args: check:
    denTest (
      { den, igloo, ... }:
      {
        imports = [ (fleet ({ inherit den; } // args)) ];
        expr = igloo.hostSees;
      }
      // check
    );
  throws = msg: {
    expectedError = {
      type = "ThrownError";
      inherit msg;
    };
  };
in
{
  flake.tests.typed-quirks = {
    test-fits-with-defaults =
      cell
        {
          value = {
            login = "tux";
          };
        }
        {
          expected = [
            {
              login = "tux";
              directories = [ ];
            }
          ];
        };

    test-missing-field-fails =
      cell
        {
          value = {
            directories = [ "a" ];
          };
        }
        (
          throws "den\\.quirks\\.homeDirs\\.\"[^\"]*user=tux\"\\.login.*(used but not defined|has no value defined)"
        );

    test-wrong-type-fails = cell {
      value = {
        login = 3;
      };
    } (throws "den\\.quirks\\.homeDirs\\.\"[^\"]*user=tux\"\\.login.*is not of type");

    test-parametric-value-checked-bound =
      cell
        {
          value =
            { user, ... }:
            {
              login = user.name;
            };
        }
        {
          expected = [
            {
              login = "tux";
              directories = [ ];
            }
          ];
        };

    test-config-dependent-value-checked =
      cell
        {
          value =
            { config, ... }:
            {
              login = config.home.username;
            };
        }
        {
          expected = [
            {
              login = "tux";
              directories = [ ];
            }
          ];
        };

    test-config-dependent-value-fails =
      cell
        {
          value =
            { config, ... }:
            {
              directories = [ config.home.username ];
            };
        }
        (
          throws "den\\.quirks\\.homeDirs\\.\"[^\"]*user=tux\"\\.login.*(used but not defined|has no value defined)"
        );

    # A transform makes a new result, which isn't checked against the type.
    test-transform-output-not-checked = cell {
      value = {
        login = "tux";
      };
      stages = pipe: [
        (pipe.transform (h: h.login))
        pipe.expose
      ];
    } { expected = [ "tux" ]; };

    test-untyped-unchanged = cell {
      value = {
        anything = 1;
      };
      typed = false;
    } { expected = [ { anything = 1; } ]; };
  };
}
