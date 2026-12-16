# #891: a predicate requiring a scope's kind matched no scope of a kind that
# isn't an entity (a `fleet`): the matcher only counted entity kinds among the
# predicate's required arguments. A scope's own kind is now compared with all of
# them; optional and inherited kinds still don't make a scope eligible.
{ denTest, lib, ... }:
let
  fleetCell =
    pred: expected:
    denTest (
      { den, igloo, ... }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
      in
      {
        den.attributes.q.description = "probe";
        den.policies.to-fleet = _: [ (resolve.to "fleet" { fleet.name = "fleet"; }) ];
        den.policies.fleet-to =
          { fleet, ... }:
          lib.concatMap
            (
              n:
              let
                host = den.hosts.x86_64-linux.${n};
              in
              [
                (resolve.to "host" { inherit host; })
                (instantiate host)
              ]
            )
            [
              "igloo"
              "iceberg"
            ];
        den.schema.flake.includes = [ den.policies.to-fleet ];
        den.schema.fleet.includes = [
          den.policies.fleet-to
          den.aspects.fleetvals
        ];
        den.schema.flake-system.excludes = [
          den.policies.system-to-os-outputs
          den.policies.system-to-hm-outputs
        ];
        den.aspects.fleetvals.q = [ "from-fleet" ];
        den.aspects.iceberg.q = [ "from-iceberg" ];
        den.policies.c =
          {
            host,
            user ? null,
            ...
          }:
          lib.optional (user == null && host.name == "igloo") (pipe.from "q" [ (pipe.collectAll pred) ]);
        den.schema.host.includes = [ den.policies.c ];
        den.hosts.x86_64-linux.igloo = { };
        den.hosts.x86_64-linux.iceberg = { };
        den.aspects.igloo.nixos =
          { q, lib, ... }:
          {
            options.seen = lib.mkOption { type = lib.types.raw; };
            config.seen = q;
          };
        expr = igloo.seen;
        inherit expected;
      }
    );
in
{
  flake.tests.issue-891-collect-nonentity-kind = {
    test-required-fleet-reaches-fleet = fleetCell ({ fleet, ... }: true) [ "from-fleet" ];
    # Controls, unchanged: an optional kind and no kind match no kinded scope.
    test-optional-fleet-matches-nothing = fleetCell (
      {
        fleet ? null,
        ...
      }:
      true
    ) [ ];
    test-argless-matches-nothing = fleetCell (_: true) [ ];
    # An ordinary host predicate still reaches the sibling host, not the fleet
    # (every host scope also carries the inherited `fleet`).
    test-host-sibling-unchanged = fleetCell ({ host, ... }: true) [ "from-iceberg" ];
  };
}
