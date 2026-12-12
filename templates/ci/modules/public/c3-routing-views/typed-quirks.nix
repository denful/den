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
  # A fleet whose hosts emit a typed value reading `config`, collected at host
  # scope and read by a host homeManager projected onto a user (a spawned node).
  spawned =
    { valid }:
    denTest (
      { den, tuxHm, ... }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
        refusal = "quirk 'homeDirs' has a type, but a value that reads `config` collected from .* into a spawned node can't be resolved with its producer's config";
        emit =
          tag:
          { config, ... }:
          {
            directories = [ config.networking.hostName ];
          }
          // lib.optionalAttrs valid { login = tag; };
      in
      {
        den.quirks.homeDirs = {
          description = "per-host settings";
          type = homeType;
        };
        den.policies.to-fleet = _: [ (resolve.to "fleet" { fleet.name = "fleet"; }) ];
        den.policies.fleet-to-hosts =
          { fleet, ... }:
          lib.concatMap (
            system:
            lib.concatMap (
              hostName:
              let
                host = den.hosts.${system}.${hostName};
              in
              [
                (resolve.to "host" { inherit host; })
                (instantiate host)
              ]
            ) (builtins.attrNames (den.hosts.${system} or { }))
          ) (builtins.attrNames (den.hosts or { }));
        den.policies.collect = _: [ (pipe.from "homeDirs" [ (pipe.collectAll ({ host, ... }: true)) ]) ];
        den.schema.flake.includes = [ den.policies.to-fleet ];
        den.schema.fleet.includes = [ den.policies.fleet-to-hosts ];
        den.schema.host.includes = [ den.policies.collect ];
        den.schema.flake-system.excludes = [
          den.policies.system-to-os-outputs
          den.policies.system-to-hm-outputs
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg.users.alice = { };
        den.aspects.igloo.nixos.networking.hostName = "igloo-cfg";
        den.aspects.iceberg.nixos.networking.hostName = "iceberg-cfg";
        den.aspects.igloo.homeDirs = emit "i";
        den.aspects.iceberg.homeDirs = emit "c";
        den.aspects.igloo.homeManager =
          { homeDirs, lib, ... }:
          {
            home.sessionVariables.DIRS = lib.concatStringsSep "," (lib.concatMap (e: e.directories) homeDirs);
          };
        den.aspects.tux.includes = [ den.batteries.host-aspects ];
        expr = tuxHm.home.sessionVariables.DIRS;
        expectedError = {
          type = "ThrownError";
          # Invalid data may first meet the check in the host-scope pass the
          # spawned node depends on, which resolves it with its producer's
          # config; otherwise the spawned node refuses it.
          msg =
            if valid then
              refusal
            else
              "(${refusal}|den\\.quirks\\.homeDirs\\.\"iceberg at [^\"]*\"\\.login.*has no value defined)";
        };
      }
    );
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

    # A spawned node's own pass can't resolve a collected value that reads
    # `config` with its producer's config, so a typed one is refused there when
    # a reader demands it, whether or not it would fit.
    test-spawned-node-refused-valid = spawned { valid = true; };
    test-spawned-node-refused-invalid = spawned { valid = false; };

    # A quirk declared by its description alone is untyped and unchanged.
    test-string-shorthand-declaration = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.quirks.notes = "free-form notes";
        den.aspects.igloo = {
          notes = [ "a" ];
          nixos =
            { notes, ... }:
            {
              options.hostSees = mkOption { type = types.raw; };
              config.hostSees = notes;
            };
        };
        expr = {
          sees = igloo.hostSees;
          inherit (den.quirks.notes) description type;
        };
        expected = {
          sees = [ "a" ];
          description = "free-form notes";
          type = null;
        };
      }
    );
  };
}
