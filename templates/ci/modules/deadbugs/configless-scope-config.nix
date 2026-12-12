# A quirk value that reads `config` at a scope that owns no config (a fleet, an
# environment) used to get `{ }` silently when it crossed to another scope (here, broadcast
# to the fleet's hosts). It
# now fails, naming the scope; a value that names `config` without reading it
# is unaffected.
{ denTest, lib, ... }:
let
  fleetCell =
    { value }:
    check:
    denTest (
      { den, igloo, ... }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
      in
      {
        den.quirks.homeDirs.description = "settings";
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
              (pipe.broadcast (
                {
                  host ? null,
                  user ? null,
                  ...
                }:
                host != null && user == null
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
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo.nixos =
          { homeDirs, ... }:
          {
            options.hostSees = lib.mkOption { type = lib.types.raw; };
            config.hostSees = homeDirs;
          };
        expr = igloo.hostSees;
      }
      // check
    );
in
{
  flake.tests.configless-scope-config = {
    test-reading-config-at-a-fleet-fails =
      fleetCell
        {
          value = { config, ... }: [ config.networking.hostName ];
        }
        {
          expectedError = {
            type = "ThrownError";
            msg = "a quirk value emitted at fleet=fleet reads `config`, but a fleet scope has no config of its own";
          };
        };

    test-naming-config-without-reading-it-passes = fleetCell {
      value = { config, ... }: [ "fleet-wide" ];
    } { expected = [ "fleet-wide" ]; };
  };
}
