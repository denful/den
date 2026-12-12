# #884: a host homeManager projected onto a user (host-aspects, a spawned node)
# reading a quirk collected across hosts, whose values read `config`, got the
# raw functions. Each value now resolves with the config of the host that
# emitted it.
{ denTest, lib, ... }:
{
  flake.tests.issue-884-spawned-collected-config = {
    test-collected-values-resolve-with-producer-config = denTest (
      { den, tuxHm, ... }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
      in
      {
        den.quirks.homeDirs.description = "per-host settings";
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
        den.aspects.igloo.homeDirs =
          { config, ... }:
          {
            directories = [ config.networking.hostName ];
          };
        den.aspects.iceberg.homeDirs =
          { config, ... }:
          {
            directories = [ config.networking.hostName ];
          };
        den.aspects.igloo.homeManager =
          { homeDirs, lib, ... }:
          {
            home.sessionVariables.DIRS = lib.concatStringsSep "," (
              lib.sort (a: b: a < b) (lib.concatMap (e: e.directories) homeDirs)
            );
          };
        den.aspects.tux.includes = [ den.batteries.host-aspects ];
        expr = tuxHm.home.sessionVariables.DIRS;
        expected = "iceberg-cfg,igloo-cfg";
      }
    );
  };
}
