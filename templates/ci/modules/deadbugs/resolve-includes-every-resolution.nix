# Two policies resolve the same entity, each with its own withIncludes. Only
# the first resolution's includes applied, and "first" followed the policies'
# names, so renaming a policy changed what landed.
{ denTest, lib, ... }:
let
  tag = n: {
    name = "tag-${n}";
    nixos.environment.etc."tag-${n}".text = "x";
  };
  mk =
    { nameX, nameY }:
    denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.pet = {
          isEntity = true;
          parent = "host";
        };
        den.policies.${nameX} =
          { host, ... }:
          [
            (den.lib.policy.resolve.withIncludes [ (tag "x") ] { pet.name = "a"; })
          ];
        den.policies.${nameY} =
          { host, ... }:
          [
            (den.lib.policy.resolve.withIncludes [ (tag "y") ] { pet.name = "a"; })
          ];
        den.schema.host.includes = [
          den.policies.${nameX}
          den.policies.${nameY}
        ];
        expr = builtins.filter (lib.hasPrefix "tag-") (builtins.attrNames igloo.environment.etc);
        expected = [
          "tag-x"
          "tag-y"
        ];
      }
    );
in
{
  flake.tests.resolve-includes-every-resolution = {
    test-x-named-first = mk {
      nameX = "a-carry-x";
      nameY = "b-carry-y";
    };
    test-y-named-first = mk {
      nameX = "b-carry-x";
      nameY = "a-carry-y";
    };
  };
}
