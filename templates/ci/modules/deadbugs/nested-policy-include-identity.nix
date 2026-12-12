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
  # #881: two DISTINCT parametric siblings under one nested parent, included by
  # one policy: each must land.
  siblings =
    {
      picks,
      parametric ? true,
      deep ? true,
    }:
    denTest (
      { den, igloo, ... }:
      let
        body =
          var: value:
          if parametric then
            { host, ... }:
            {
              nixos.environment.variables.${var} = value;
            }
          else
            { nixos.environment.variables.${var} = value; };
        parent = if deep then den.aspects.test.foo else den.aspects.foo2;
      in
      {
        den.hosts.x86_64-linux.igloo = { };
        den.schema.host.includes = [ den.policies.test ];
        den.policies.test = { host, ... }: map (n: den.lib.policy.include parent.${n}) picks;
        den.aspects.test.foo.bar = body "BAR" "bar";
        den.aspects.test.foo.baz = body "BAZ" "baz";
        den.aspects.foo2.bar = body "BAR" "bar";
        den.aspects.foo2.baz = body "BAZ" "baz";
        expr = [
          (igloo.environment.variables ? BAR)
          (igloo.environment.variables ? BAZ)
        ];
        expected = [
          (builtins.elem "bar" picks)
          (builtins.elem "baz" picks)
        ];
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
    test-parametric-siblings = siblings {
      picks = [
        "bar"
        "baz"
      ];
    };
    test-parametric-siblings-reversed = siblings {
      picks = [
        "baz"
        "bar"
      ];
    };
    test-parametric-sibling-bar-alone = siblings { picks = [ "bar" ]; };
    test-parametric-sibling-baz-alone = siblings { picks = [ "baz" ]; };
    test-static-siblings = siblings {
      picks = [
        "bar"
        "baz"
      ];
      parametric = false;
    };
    test-parametric-siblings-depth-two = siblings {
      picks = [
        "bar"
        "baz"
      ];
      deep = false;
    };
    # One path included twice and an equal leaf name under another parent, all
    # parametric at depth three: one contribution per full path.
    test-parametric-depth-three-per-path = denTest (
      { den, igloo, ... }:
      let
        contrib =
          label:
          { host, ... }:
          {
            nixos.testList = [ label ];
          };
      in
      {
        den.hosts.x86_64-linux.igloo = { };
        den.schema.host.includes = [ den.policies.test ];
        den.policies.test =
          { host, ... }:
          map den.lib.policy.include [
            den.aspects.test.foo.bar
            den.aspects.test.foo.bar
            den.aspects.test.other.bar
          ];
        den.aspects.test.foo.bar = contrib "foo/bar";
        den.aspects.test.other.bar = contrib "other/bar";
        den.aspects.igloo.nixos.options.testList = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
        };
        expr = lib.sort lib.lessThan igloo.testList;
        expected = [
          "foo/bar"
          "other/bar"
        ];
      }
    );
  };
}
