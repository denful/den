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
      read ? v: v,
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
          config.hostSees = read homeDirs;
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

    # The check runs when a value is demanded, not when it's emitted. Passing an
    # exposed value up demands it (Den tells deferred values from plain ones),
    # so even a reader that only counts the pool runs the check on this path.
    test-shape-only-read-checked-when-exposed =
      cell
        {
          value = {
            directories = [ "a" ];
          };
          read = builtins.length;
        }
        (
          throws "den\\.quirks\\.homeDirs\\.\"[^\"]*user=tux\"\\.login.*(used but not defined|has no value defined)"
        );

    # Demanding an element runs the check, even without reading the missing field.
    test-element-demanded-checked =
      cell
        {
          value = {
            directories = [ "a" ];
          };
          read = v: builtins.seq (builtins.head v) "demanded";
        }
        (
          throws "den\\.quirks\\.homeDirs\\.\"[^\"]*user=tux\"\\.login.*(used but not defined|has no value defined)"
        );

    # Collected from another scope, a value that doesn't fit names its source.
    test-collected-mismatch-names-source = denTest (
      { den, tuxHm, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.quirks.homeDirs = {
          description = "per-user home settings";
          type = homeType;
        };
        den.policies.coll =
          { user, ... }:
          [
            (den.lib.policy.pipe.from "homeDirs" [
              (den.lib.policy.pipe.collectAll (
                {
                  host,
                  user ? null,
                  ...
                }:
                user == null
              ))
            ])
          ];
        den.schema.user.includes = [ den.policies.coll ];
        den.aspects.igloo.homeDirs = {
          login = 3;
        };
        den.aspects.tux.homeManager =
          { homeDirs, ... }:
          {
            options.userSees = mkOption { type = types.raw; };
            config.userSees = homeDirs;
          };
        expr = tuxHm.userSees;
        expectedError = {
          type = "ThrownError";
          msg = "den\\.quirks\\.homeDirs\\.\"igloo at host=igloo,system=x86_64-linux\"\\.login.*is not of type";
        };
      }
    );

    # Broadcast to the host's users, a value that doesn't fit names its source.
    test-broadcast-mismatch-names-source = denTest (
      { den, tuxHm, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.quirks.homeDirs = {
          description = "per-user home settings";
          type = homeType;
        };
        den.policies.bc =
          {
            host,
            user ? null,
            ...
          }:
          lib.optional (user == null) (
            den.lib.policy.pipe.from "homeDirs" [
              (den.lib.policy.pipe.broadcast (
                {
                  user ? null,
                  ...
                }:
                user != null
              ))
            ]
          );
        den.schema.host.includes = [ den.policies.bc ];
        den.aspects.igloo.homeDirs = {
          login = 3;
        };
        den.aspects.tux.homeManager =
          { homeDirs, ... }:
          {
            options.userSees = mkOption { type = types.raw; };
            config.userSees = homeDirs;
          };
        expr = tuxHm.userSees;
        expectedError = {
          type = "ThrownError";
          msg = "den\\.quirks\\.homeDirs\\.\"igloo at host=igloo,system=x86_64-linux\"\\.login.*is not of type";
        };
      }
    );

    # Read where it was emitted, too: assembling the pool demands each value,
    # so a reader that only counts it still runs the check.
    test-shape-only-read-checked-locally = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.quirks.homeDirs = {
          description = "per-user home settings";
          type = homeType;
        };
        den.aspects.igloo = {
          homeDirs = {
            directories = [ "a" ];
          };
          nixos =
            { homeDirs, ... }:
            {
              options.hostSees = mkOption { type = types.raw; };
              config.hostSees = builtins.length homeDirs;
            };
        };
        expr = igloo.hostSees;
        expectedError = {
          type = "ThrownError";
          msg = "den\\.quirks\\.homeDirs\\.\"igloo at host=igloo,system=x86_64-linux\"\\.login.*(used but not defined|has no value defined)";
        };
      }
    );

    # Collected from another host in the final pass, a value that reads `config`
    # is resolved at its source and checked there.
    test-cross-host-config-dependent-checked = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.hosts.x86_64-linux.iceberg = { };
        den.quirks.homeDirs = {
          description = "per-host settings";
          type = homeType;
        };
        den.policies.peers =
          { host, ... }:
          lib.optional (host.name == "igloo") (
            den.lib.policy.pipe.from "homeDirs" [
              (den.lib.policy.pipe.collectAll ({ host, ... }: host.name == "iceberg"))
            ]
          );
        den.schema.host.includes = [ den.policies.peers ];
        den.aspects.iceberg.homeDirs =
          { config, ... }:
          {
            directories = [ config.networking.hostName ];
          };
        den.aspects.igloo.nixos =
          { homeDirs, ... }:
          {
            options.hostSees = mkOption { type = types.raw; };
            config.hostSees = homeDirs;
          };
        expr = igloo.hostSees;
        expectedError = {
          type = "ThrownError";
          msg = "den\\.quirks\\.homeDirs\\.\"iceberg at host=iceberg,system=x86_64-linux\"\\.login.*(used but not defined|has no value defined)";
        };
      }
    );
  };
}
