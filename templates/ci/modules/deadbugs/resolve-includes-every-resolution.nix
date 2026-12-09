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
  # tux resolved twice, once with withIncludes [ admin ]: admin reaches tux
  # in any order, and its host-class content stays with tux.
  adminOrder =
    policies:
    denTest (
      { den, igloo, ... }:
      {
        den.migrations.user-host-content.acknowledged = true;
        den.hosts.x86_64-linux.igloo.users = {
          tux = { };
          pingu = { };
        };
        den.schema.host.excludes = [ den.policies.host-to-users ];
        den.aspects.admin = {
          user.extraGroups = [ "wheel" ];
          nixos.environment.etc.admin.text = "admin";
        };
        den.policies = policies den;
        den.aspects.igloo.includes = map (n: den.policies.${n}) (builtins.attrNames (policies den));
        expr = {
          tux = builtins.elem "wheel" (igloo.users.users.tux.extraGroups or [ ]);
          pingu = builtins.elem "wheel" (igloo.users.users.pingu.extraGroups or [ ]);
          host = igloo.environment.etc.admin.text or null;
        };
        expected = {
          tux = true;
          pingu = false;
          host = null;
        };
      }
    );
  withAdmin =
    den: host:
    den.lib.policy.resolve.to.withIncludes "user" [ den.aspects.admin ] { user = host.users.tux; };
  plainTux = den: host: den.lib.policy.resolve.to "user" { user = host.users.tux; };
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
    test-same-policy-plain-first = adminOrder (den: {
      my-users =
        { host, ... }:
        [
          (plainTux den host)
          (withAdmin den host)
        ];
    });
    test-same-policy-admin-first = adminOrder (den: {
      my-users =
        { host, ... }:
        [
          (withAdmin den host)
          (plainTux den host)
        ];
    });
    test-two-policies-plain-first = adminOrder (den: {
      a-plain-tux = { host, ... }: [ (plainTux den host) ];
      b-with-admin = { host, ... }: [ (withAdmin den host) ];
    });
    test-two-policies-admin-first = adminOrder (den: {
      a-with-admin = { host, ... }: [ (withAdmin den host) ];
      b-plain-tux = { host, ... }: [ (plainTux den host) ];
    });
  };
}
