# A quirk value that reads `config` at a scope that owns no config (a fleet, an
# environment) used to read the config of whatever scope it landed in (here, a
# host reading a fleet's value got the host's own config). Reading `config`
# there now fails, lazily where the value is resolved, naming the quirk, the
# aspect and the scope's kind. A value that takes `config` without reading it,
# and everything else about how the value is bound and checked, is unchanged.
{ denTest, lib, ... }:
let
  homeType = lib.types.submodule {
    options.login = lib.mkOption { type = lib.types.str; };
    options.directories = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
  };
  fleetCell =
    {
      value,
      typed ? false,
      hmReader ? false,
      hostModuleArgs ? { },
    }:
    check:
    denTest (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
      in
      {
        den.attributes.homeDirs = {
          description = "settings";
        }
        // lib.optionalAttrs typed { type = homeType; };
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
        den.policies.broadcast =
          {
            fleet,
            host ? null,
            ...
          }:
          lib.optional (host == null) (
            pipe.from "homeDirs" [
              # `host` required: broadcast reaches the scopes whose kind the
              # predicate names as a required argument.
              (pipe.broadcast (
                {
                  host,
                  user ? null,
                  ...
                }:
                user == null
              ))
            ]
          );
        den.aspects.fleetvals.homeDirs = value;
        den.schema.flake.includes = [ den.policies.to-fleet ];
        den.schema.fleet.includes = [
          den.policies.fleet-to-hosts
          den.policies.broadcast
          den.aspects.fleetvals
        ];
        den.schema.flake-system.excludes = [
          den.policies.system-to-os-outputs
          den.policies.system-to-hm-outputs
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.nixos =
          { homeDirs, ... }:
          {
            options.hostSees = lib.mkOption { type = lib.types.raw; };
            config.hostSees = homeDirs;
            config._module.args = hostModuleArgs;
          };
        den.aspects.tux.homeManager =
          { homeDirs, ... }:
          {
            options.userSees = lib.mkOption { type = lib.types.raw; };
            config.userSees = homeDirs;
          };
        expr = if hmReader then tuxHm.userSees else igloo.hostSees;
      }
      // check
    );
  refused = arg: {
    expectedError = {
      type = "ThrownError";
      msg = "den\\.attributes\\.homeDirs \\(emitted by fleetvals at fleet=fleet\\) reads `${arg}`, but a fleet scope has no config of its own";
    };
  };
in
{
  flake.tests.configless-scope-config = {
    test-fleet-value-reading-config-refused = fleetCell {
      value = { config, ... }: [ config.networking.hostName ];
    } (refused "config");

    # Taking `config` without reading it is fine: only a read fails.
    test-fleet-value-taking-config-unread-passes = fleetCell {
      value = { config, ... }: [ "fleet-wide" ];
    } { expected = [ "fleet-wide" ]; };

    # The value's type is still checked: unread `config` doesn't skip it.
    test-typed-unread-config-still-type-checked =
      fleetCell
        {
          typed = true;
          value =
            { config, ... }:
            {
              directories = [ "x" ];
            };
        }
        {
          expectedError = {
            type = "ThrownError";
            msg = "den\\.attributes\\.homeDirs\\..*\\.login.*has no value defined";
          };
        };

    # A module argument still comes from the reader, and an optional Den arg
    # the value's scope doesn't bind still takes its default, not a same-named
    # module argument (#882).
    test-module-arg-and-optional-default-kept = fleetCell {
      value =
        {
          config,
          pkgs,
          user ? null,
          ...
        }:
        [ "${pkgs.hello.pname}:${if user == null then "default" else "leaked"}" ];
      hostModuleArgs.user = "sentinel";
    } { expected = [ "hello:default" ]; };

    # A parent config (`osConfig`, read in a home) is refused the same way and
    # named; taking it without reading it passes.
    test-parent-config-read-refused = fleetCell {
      hmReader = true;
      value = { osConfig, ... }: [ osConfig.networking.hostName ];
    } (refused "osConfig");
    test-parent-config-unread-passes = fleetCell {
      hmReader = true;
      value = { osConfig, ... }: [ "w" ];
    } { expected = [ "w" ]; };

    # A kind instantiated by a policy owns its config: its config-reading value,
    # broadcast to a host, resolves with that config and isn't refused.
    test-policy-instantiated-kind-not-refused = denTest (
      { den, igloo, ... }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
      in
      {
        den.attributes.homeDirs.description = "settings";
        den.schema.box = {
          isEntity = true;
          parent = "fleet";
        };
        den.policies.to-fleet = _: [ (resolve.to "fleet" { fleet.name = "fleet"; }) ];
        den.policies.fleet-to =
          { fleet, ... }:
          [
            (resolve.to "host" { host = den.hosts.x86_64-linux.igloo; })
            (instantiate den.hosts.x86_64-linux.igloo)
            (resolve.to "box" { box = den.hosts.x86_64-linux.boxhost; })
            (instantiate den.hosts.x86_64-linux.boxhost)
          ];
        den.policies.bc =
          { box, ... }:
          [
            (pipe.from "homeDirs" [
              (pipe.broadcast (
                {
                  host,
                  user ? null,
                  ...
                }:
                user == null
              ))
            ])
          ];
        den.aspects.boxvals.homeDirs = { config, ... }: [ config.networking.hostName ];
        den.schema.flake.includes = [ den.policies.to-fleet ];
        den.schema.fleet.includes = [ den.policies.fleet-to ];
        den.schema.box.includes = [
          den.policies.bc
          den.aspects.boxvals
        ];
        den.schema.flake-system.excludes = [
          den.policies.system-to-os-outputs
          den.policies.system-to-hm-outputs
        ];
        den.hosts.x86_64-linux.igloo = { };
        den.hosts.x86_64-linux.boxhost = { };
        den.aspects.boxhost.nixos.networking.hostName = "box-cfg";
        den.aspects.igloo.nixos =
          { homeDirs, ... }:
          {
            options.hostSees = lib.mkOption { type = lib.types.raw; };
            config.hostSees = homeDirs;
          };
        expr = igloo.hostSees;
        expected = [ "box-cfg" ];
      }
    );
    # At a scope with no config, a value taking only Den args, one of them
    # inherited from a parent scope (`fleet` here), resolves where it was
    # emitted as before; only values taking `config` are deferred.
    test-den-args-only-value-at-configless-scope-resolves = denTest (
      { den, igloo, ... }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
      in
      {
        den.attributes.homeDirs.description = "settings";
        den.schema.env = {
          isEntity = true;
          parent = "fleet";
        };
        den.policies.to-fleet = _: [ (resolve.to "fleet" { fleet.name = "fleet"; }) ];
        den.policies.fleet-to =
          { fleet, ... }:
          [
            (resolve.to "host" { host = den.hosts.x86_64-linux.igloo; })
            (instantiate den.hosts.x86_64-linux.igloo)
            (resolve.to "env" { env.name = "prod"; })
          ];
        den.policies.bc =
          { env, ... }:
          [
            (pipe.from "homeDirs" [
              (pipe.broadcast (
                {
                  host,
                  user ? null,
                  ...
                }:
                user == null
              ))
            ])
          ];
        den.aspects.envvals.homeDirs = { env, fleet, ... }: [ "${env.name}@${fleet.name}" ];
        den.schema.flake.includes = [ den.policies.to-fleet ];
        den.schema.fleet.includes = [ den.policies.fleet-to ];
        den.schema.env.includes = [
          den.policies.bc
          den.aspects.envvals
        ];
        den.schema.flake-system.excludes = [
          den.policies.system-to-os-outputs
          den.policies.system-to-hm-outputs
        ];
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo.nixos =
          { homeDirs, ... }:
          {
            options.hostSees = lib.mkOption { type = lib.types.raw; };
            config.hostSees = homeDirs;
          };
        expr = igloo.hostSees;
        expected = [ "prod@fleet" ];
      }
    );

  };
}
