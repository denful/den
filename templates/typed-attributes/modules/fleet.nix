# How the values move. Each host collects every host's servicePorts, tagged
# with the host it came from, and takes its users' persist and backupTargets.
{ den, lib, ... }:
let
  inherit (den.lib.policy) pipe;
in
{
  den.policies.fleet-services =
    {
      host,
      user ? null,
      ...
    }:
    lib.optional (user == null) (
      pipe.from "servicePorts" [
        (pipe.collectAll ({ host, ... }: true))
        pipe.withProvenance
      ]
    );

  den.schema.host.includes = [
    den.policies.fleet-services
    (den.batteries.user-attributes {
      attributes = [
        "persist"
        "backupTargets"
      ];
    })
  ];
}
