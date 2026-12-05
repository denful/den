# Regression: a policy firing below its registrant (a `{ host, user }` policy
# on a host fires at each user) delivers its includes inside den's provenance
# wrapper, and every wrapper of one firing had the same name. The walk kept
# the first, so a second include was lost, anonymous or named. Each include
# of a firing now arrives; a firing per user delivers one copy per user.
{ denTest, lib, ... }:
let
  mine =
    igloo:
    lib.sort lib.lessThan (
      map (lib.removePrefix "pip-") (builtins.filter (lib.hasPrefix "pip-") igloo.boot.kernelParams)
    );
  kp = v: { nixos.boot.kernelParams = [ "pip-${v}" ]; };
  users = {
    tux = { };
    pingu = { };
  };
  policy = name: fn: {
    __isPolicy = true;
    inherit name fn;
  };
  # `tags` are the includes in the order the policy returns them; `perUser`
  # suffixes each with the firing's user.
  userPolicy =
    den: tags: perUser:
    policy "pippol" (
      { host, user, ... }:
      map (t: den.lib.policy.include (kp (if perUser then "${t}-${user.name}" else t))) tags
    );
  cell =
    {
      pol,
      fan ? false,
      twice ? false,
      also ? null,
      expected,
    }:
    denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users = users;
        den.aspects.par =
          let
            p = pol den;
            body.includes = [ p ] ++ lib.optional twice p ++ lib.optional (also != null) (also den);
          in
          if fan then { user, ... }: body else body;
        den.aspects.igloo.includes = [ den.aspects.par ];
        den.aspects.pipN1 = kp "n1";
        den.aspects.pipN2 = kp "n2";
        expr = mine igloo;
        inherit expected;
      }
    );
  both = [
    "a-pingu"
    "a-tux"
    "b-pingu"
    "b-tux"
  ];
  two = [
    "a1-pingu"
    "a1-tux"
    "a2-pingu"
    "a2-tux"
    "b1-pingu"
    "b1-tux"
    "b2-pingu"
    "b2-tux"
  ];
in
{
  flake.tests.deadbugs.policy-include-pair-below-registrant = {

    # One firing per user, each delivering both includes once.
    test-anon-pair = cell {
      pol = den: userPolicy den [ "a" "b" ] true;
      expected = both;
    };
    test-anon-pair-reversed = cell {
      pol = den: userPolicy den [ "b" "a" ] true;
      expected = both;
    };
    test-anon-pair-fan = cell {
      pol = den: userPolicy den [ "a" "b" ] true;
      fan = true;
      expected = both;
    };
    test-anon-pair-fan-reversed = cell {
      pol = den: userPolicy den [ "b" "a" ] true;
      fan = true;
      expected = both;
    };

    # The reported shape: identical content across the two firings.
    test-anon-pair-untagged = cell {
      pol = den: userPolicy den [ "a" "b" ] false;
      expected = [
        "a"
        "a"
        "b"
        "b"
      ];
    };

    # Equal values are still two includes of the firing.
    test-anon-equal-pair = cell {
      pol = den: userPolicy den [ "eq" "eq" ] true;
      expected = [
        "eq-pingu"
        "eq-pingu"
        "eq-tux"
        "eq-tux"
      ];
    };

    # One include: one copy per firing.
    test-anon-single = cell {
      pol = den: userPolicy den [ "a" ] true;
      expected = [
        "a-pingu"
        "a-tux"
      ];
    };

    # The same policy value included twice is one registration: its firings
    # are reached twice and collapse.
    test-anon-pair-included-twice = cell {
      pol = den: userPolicy den [ "a" "b" ] true;
      twice = true;
      expected = both;
    };

    # Two distinct policies named alike: under a fan the second is renamed
    # with the fan's binding (`…/{…@user=…}/pippol#1`), which an identity
    # cuts at `/{`; the include's place must survive that cut.
    test-two-same-named-fan = cell {
      pol = den: userPolicy den [ "a1" "b1" ] true;
      also = den: userPolicy den [ "a2" "b2" ] true;
      fan = true;
      expected = two;
    };
    test-two-same-named = cell {
      pol = den: userPolicy den [ "a1" "b1" ] true;
      also = den: userPolicy den [ "a2" "b2" ] true;
      expected = two;
    };

    # Named includes: both arrive, each named aspect once.
    test-named-pair = cell {
      pol =
        den:
        policy "pipnamed" (
          { host, user, ... }:
          [
            (den.lib.policy.include den.aspects.pipN1)
            (den.lib.policy.include den.aspects.pipN2)
          ]
        );
      expected = [
        "n1"
        "n2"
      ];
    };

    # Control: a `{ host }` policy fires at the host, where it is registered,
    # so its includes are not wrapped.
    test-host-pair = cell {
      pol =
        den:
        policy "piphost" (
          { host, ... }:
          [
            (den.lib.policy.include (kp "a"))
            (den.lib.policy.include (kp "b"))
          ]
        );
      expected = [
        "a"
        "b"
      ];
    };
  };
}
