# Every exclude form stops an explicitly included battery, as the excludes
# list does: a policy.exclude effect, early (an included policy) or at
# dispatch (a schema policy). Reported in an external review.
{ denTest, lib, ... }:
let
  base = {
    den.hosts.x86_64-linux.igloo.users.tux = { };
    den.aspects.tux.nixos.environment.etc.own.text = "x";
    den.aspects.tux.provides.to-hosts.nixos.environment.etc.prov.text = "x";
  };
  out = igloo: {
    own = igloo.environment.etc ? own;
    prov = igloo.environment.etc ? prov;
  };
  # forms: L = aspect excludes list; E = policy.exclude from igloo's includes
  # (early path); S = the same policy on den.schema.host.includes.
  form =
    den: f: x:
    if f == "L" then
      { den.aspects.igloo.excludes = [ x ]; }
    else if f == "E" then
      {
        den.aspects.igloo.includes = [
          (den.lib.policy.mkPolicy "ex" ({ host, ... }: [ (den.lib.policy.exclude x) ]))
        ];
      }
    else
      {
        den.schema.host.includes = [
          (den.lib.policy.mkPolicy "ex" ({ host, ... }: [ (den.lib.policy.exclude x) ]))
        ];
      };
  cells =
    battery: expected:
    lib.listToAttrs (
      map
        (f: {
          name = "test-explicit-${battery}-${f}";
          value = denTest (
            { den, igloo, ... }:
            {
              imports = [
                base
                (form den f den.batteries.${battery})
                { den.aspects.igloo.includes = [ den.batteries.${battery} ]; }
              ];
              expr = out igloo;
              inherit expected;
            }
          );
        })
        [
          "L"
          "E"
          "S"
        ]
    );
in
{
  flake.tests.deadbugs.issue-694-exclude-forms-explicit =
    # Control (no exclude).
    {
      test-ctl-explicit = denTest (
        { den, igloo, ... }:
        {
          imports = [ base ];
          den.aspects.igloo.includes = [
            den.batteries.user-aspects
            den.batteries.mutual-provider
          ];
          expr = out igloo;
          expected = {
            own = true;
            prov = true;
          };
        }
      );
    }
    // cells "user-aspects" {
      own = false;
      prov = false;
    }
    // cells "mutual-provider" {
      own = false;
      prov = false;
    };
}
