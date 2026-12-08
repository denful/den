{ denTest, lib, ... }:
let
  # #857: a nested aspect included by a policy was renamed by position
  # (`<policy:name>[i]`), so two includes of it emitted twice.
  mk =
    {
      nested,
      onAspect ? false,
    }:
    denTest (
      { den, igloo, ... }:
      let
        nixosMod =
          { host, ... }:
          {
            options.testList = lib.mkOption { type = lib.types.listOf lib.types.str; };
            config.testList = [ host.name ];
          };
        body =
          if onAspect then
            { host, ... }:
            {
              nixos = nixosMod;
            }
          else
            { nixos = nixosMod; };
        target = if nested then den.aspects.foo.bar else den.aspects.baz;
      in
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.host.includes = [ den.policies.test ];
        den.policies.test =
          { host, ... }:
          [
            (den.lib.policy.include target)
            (den.lib.policy.include target)
          ];
        den.aspects.baz = body;
        den.aspects.foo.bar = body;
        expr = igloo.testList;
        expected = [ "igloo" ];
      }
    );
in
{
  flake.tests.nested-policy-include-identity = {
    test-top-level = mk { nested = false; };
    test-nested = mk { nested = true; };
    test-nested-parametric = mk {
      nested = true;
      onAspect = true;
    };
  };
}
