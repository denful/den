# A policy that reaches a scope only through late dispatch, and returns only
# pipe effects there, lost them: late dispatch emitted a firing's effects only
# when it returned an include, route, instantiate, provide, exclude or spawn.
# A `{ host, user }` policy registered at the host reaches its users late.
{ denTest, lib, ... }:
let
  base =
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.attributes.lp-items.description = "items";
      den.aspects.tux.lp-items = [
        { n = "a"; }
        { n = "b"; }
      ];
      den.aspects.igloo.nixos =
        { lp-items, ... }:
        {
          boot.kernelParams = map (i: "lp-${i.n}") lp-items;
        };
    };
  # `late`: registered at the host aspect, so it fires at tux only by late
  # dispatch. Otherwise at the user schema, so tux's own dispatch fires it.
  cell =
    late: effects:
    denTest (
      { den, igloo, ... }@args:
      {
        imports = [ (base args) ];
        den.policies.lp = { host, user, ... }: effects den;
        den.aspects.igloo.includes = lib.optional late den.policies.lp;
        den.schema.user.includes = lib.optional (!late) den.policies.lp;
        expr = lib.sort lib.lessThan (builtins.filter (lib.hasPrefix "lp-") igloo.boot.kernelParams);
        expected = [
          "lp-a"
          "lp-b"
        ];
      }
    );
  expose = den: [ (den.lib.policy.pipe.from "lp-items" [ den.lib.policy.pipe.expose ]) ];
  broadcast = den: [
    (den.lib.policy.pipe.from "lp-items" [ (den.lib.policy.pipe.broadcast ({ host, ... }: true)) ])
  ];
  withInclude = pipes: den: [ (den.lib.policy.include { name = "lp-noop"; }) ] ++ pipes den;
in
{
  flake.tests.late-pipe-only-policy = {
    test-late-expose-only = cell true expose;
    test-late-broadcast-only = cell true broadcast;
    test-late-expose-with-include = cell true (withInclude expose);
    test-late-broadcast-with-include = cell true (withInclude broadcast);
    test-direct-expose-only = cell false expose;
    test-direct-broadcast-only = cell false broadcast;
  };
}
