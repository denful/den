# Regression: under a fanned `{ user, ... }:` parent, a second anonymous
# inline child was silently dropped. Two anonymous siblings gave only the
# first; without the fan both appeared. Each authored sibling is kept once
# across the fan: static content stays one copy per declaration whatever the
# number of users.
{ denTest, lib, ... }:
let
  kp = igloo: builtins.filter (lib.hasPrefix "fas-") igloo.boot.kernelParams;
  grp = igloo: u: builtins.filter (lib.hasPrefix "fas-") igloo.users.users.${u}.extraGroups;
  static = tag: { nixos.boot.kernelParams = [ "fas-${tag}" ]; };
  shared = static "rep";
  kids = {
    a = static "a";
    b = static "b";
    eq1 = static "eq";
    eq2 = static "eq";
    rep = shared;
    named = {
      name = "fasNamed";
      nixos.boot.kernelParams = [ "fas-named" ];
    };
    param =
      { user, ... }:
      {
        nixos.users.users.${user.name}.extraGroups = [ "fas-param-${user.name}" ];
      };
  };
  pt = {
    pingu = { };
    tux = { };
  };
  tz = {
    tux = { };
    zed = { };
  };
  # `includeIf` siblings carry a generated name, indexed like an anonymous one.
  kidOf =
    den: n:
    if lib.hasPrefix "if-" n then
      den.lib.aspects.fx.includes.includeIf (_: true) [ (static (lib.removePrefix "if-" n)) ]
    else
      kids.${n};
  cell =
    {
      order,
      expected,
      users ? pt,
      fan ? true,
      read ? igloo: {
        kp = kp igloo;
        groups = lib.genAttrs (builtins.attrNames users) (grp igloo);
      },
    }:
    denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users = users;
        den.aspects.par =
          if fan then
            { user, ... }:
            {
              includes = map (kidOf den) order;
            }
          else
            { includes = map (kidOf den) order; };
        den.aspects.igloo.includes = [ den.aspects.par ];
        expr = read igloo;
        inherit expected;
      }
    );
  # Two parents whose authored names contain `/{`, each with a first anonymous
  # child registering its own host policy. A name's `/{` is the author's, not
  # a binding: each child stays under its own parent.
  braced =
    fan:
    denTest (
      { den, igloo, ... }:
      let
        anonWithPolicy = tag: {
          includes = [
            {
              __isPolicy = true;
              name = "fas-policy-${tag}";
              fn =
                { host, ... }:
                [
                  (den.lib.policy.include {
                    name = "fas-review-${tag}";
                    nixos.boot.kernelParams = [ "fas-review-${tag}" ];
                  })
                ];
            }
          ];
        };
        role = tag: {
          name = "roles/{${tag}}";
          includes =
            if fan then
              [
                (
                  { user, ... }:
                  {
                    includes = [ (anonWithPolicy tag) ];
                  }
                )
              ]
            else
              [ (anonWithPolicy tag) ];
        };
      in
      {
        den.hosts.x86_64-linux.igloo.users = pt;
        den.aspects.igloo.includes = [
          (role "one")
          (role "two")
        ];
        expr = lib.sort lib.lessThan (kp igloo);
        expected = [
          "fas-review-one"
          "fas-review-two"
        ];
      }
    );
  noGroups = users: lib.mapAttrs (_: _: [ ]) users;
  # The merged list reverses definition order, with or without a fan.
  static2 = users: kps: {
    kp = kps;
    groups = noGroups users;
  };
  # A `{ user, ... }:` child under the fan: only the first user is read here,
  # the other users' copies are the per-user binding's concern, not this one.
  firstUser = igloo: {
    kp = kp igloo;
    pingu = grp igloo "pingu";
  };
in
{
  flake.tests.fan-anon-sibling = {
    test-two-distinct = cell {
      order = [
        "a"
        "b"
      ];
      expected = static2 pt [
        "fas-b"
        "fas-a"
      ];
    };
    test-two-distinct-reversed = cell {
      order = [
        "b"
        "a"
      ];
      expected = static2 pt [
        "fas-a"
        "fas-b"
      ];
    };
    test-two-distinct-other-first-user = cell {
      users = tz;
      order = [
        "a"
        "b"
      ];
      expected = static2 tz [
        "fas-b"
        "fas-a"
      ];
    };
    test-two-equal = cell {
      order = [
        "eq1"
        "eq2"
      ];
      expected = static2 pt [
        "fas-eq"
        "fas-eq"
      ];
    };
    test-two-equal-other-first-user = cell {
      users = tz;
      order = [
        "eq1"
        "eq2"
      ];
      expected = static2 tz [
        "fas-eq"
        "fas-eq"
      ];
    };
    test-repeated-reference = cell {
      order = [
        "rep"
        "rep"
      ];
      expected = static2 pt [
        "fas-rep"
        "fas-rep"
      ];
    };
    test-no-fan-two-distinct = cell {
      fan = false;
      order = [
        "a"
        "b"
      ];
      expected = static2 pt [
        "fas-b"
        "fas-a"
      ];
    };
    test-no-fan-two-equal = cell {
      fan = false;
      order = [
        "eq1"
        "eq2"
      ];
      expected = static2 pt [
        "fas-eq"
        "fas-eq"
      ];
    };
    test-no-fan-repeated-reference = cell {
      fan = false;
      order = [
        "rep"
        "rep"
      ];
      expected = static2 pt [
        "fas-rep"
        "fas-rep"
      ];
    };
    test-two-include-if = cell {
      order = [
        "if-c"
        "if-d"
      ];
      expected = static2 pt [
        "fas-d"
        "fas-c"
      ];
    };
    test-no-fan-two-include-if = cell {
      fan = false;
      order = [
        "if-c"
        "if-d"
      ];
      expected = static2 pt [
        "fas-d"
        "fas-c"
      ];
    };
    test-braced-parent-names = braced false;
    test-braced-parent-names-fanned = braced true;
    test-named-sibling = cell {
      order = [
        "named"
        "a"
      ];
      expected = static2 pt [
        "fas-a"
        "fas-named"
      ];
    };
    test-parametric-child = cell {
      order = [ "param" ];
      read = firstUser;
      expected = {
        kp = [ ];
        pingu = [ "fas-param-pingu" ];
      };
    };
    test-mixed = cell {
      order = [
        "a"
        "named"
        "param"
        "b"
      ];
      read = firstUser;
      expected = {
        kp = [
          "fas-b"
          "fas-named"
          "fas-a"
        ];
        pingu = [ "fas-param-pingu" ];
      };
    };
  };
}
