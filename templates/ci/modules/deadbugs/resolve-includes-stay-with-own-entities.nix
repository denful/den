# An include a policy returns beside its resolve goes to the entities that
# policy resolves. Beside a plain `resolve` it also reached entities other
# policies resolved at the same scope; `resolve.to` already kept it to its own.
{ denTest, lib, ... }:
let
  # Writes a file named after each pet it reaches.
  tag =
    { pet, ... }:
    {
      nixos.environment.etc."tag-${pet.name}".text = "x";
    };
  mk =
    resolveOf:
    denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.pet = {
          isEntity = true;
          parent = "host";
        };
        den.policies.p1-pet-a =
          { host, ... }:
          [
            (resolveOf den { pet.name = "a"; })
            (den.lib.policy.include tag)
          ];
        den.policies.p2-pet-b = { host, ... }: [ (resolveOf den { pet.name = "b"; }) ];
        den.schema.host.includes = [
          den.policies.p1-pet-a
          den.policies.p2-pet-b
        ];
        expr = builtins.filter (lib.hasPrefix "tag-") (builtins.attrNames igloo.environment.etc);
        expected = [ "tag-a" ];
      }
    );
in
{
  flake.tests.resolve-includes-stay-with-own-entities = {
    test-plain-resolve = mk (den: den.lib.policy.resolve);
    test-resolve-to = mk (den: den.lib.policy.resolve.to "pet");
  };
}
