{ denTest, lib, ... }:
let
  # Two different aspects claiming one explicit `name` in one scope used to
  # keep whichever was included first and drop the other without a word.
  # They now throw, naming the identity and both declarations. The same
  # declaration reached twice, or through an alias, is still one aspect.
  ours = igloo: lib.sort lib.lessThan (builtins.filter (lib.hasPrefix "nc-") igloo.boot.kernelParams);
  kp = v: { boot.kernelParams = [ v ]; };

  posOf =
    v:
    let
      p = builtins.unsafeGetAttrPos "name" v;
    in
    "${toString p.file}:${toString p.line}:${toString p.column}";
  named = v: "the `name` at ${posOf v}";
  collision =
    id: first: second:
    lib.escapeRegex "claim the identity `${id}` in scope host=igloo,system=x86_64-linux: ${first}, and ${second}.";

  qa = {
    name = "nc-q";
    nixos = kp "nc-from-qa";
  };
  qb = {
    name = "nc-q";
    nixos = kp "nc-from-qb";
  };
  t = {
    name = "nc-s";
    nixos = kp "nc-from-t";
  };
  gy = {
    name = "x";
    nixos = kp "nc-from-gy";
  };
  hv = {
    name = "nc-dup";
    nixos = kp "nc-from-hv";
  };
  hw = {
    name = "nc-dup";
    nixos = kp "nc-from-hw";
  };
  my = {
    name = "nc-mx";
    nixos = kp "nc-from-my";
  };
  excludedB =
    order:
    cell (
      { den, ... }:
      {
        den.aspects.nc-ra = {
          name = "nc-r";
          nixos = kp "nc-from-ra";
        };
        den.aspects.nc-rb = {
          name = "nc-r";
          nixos = kp "nc-from-rb";
        };
        den.aspects.igloo.includes = order den;
        den.aspects.igloo.excludes = [ den.aspects.nc-rb ];
      }
    );
  substituted =
    {
      order,
      replacementName,
      pinDefinition ? true,
    }:
    cell (
      { den, ... }:
      {
        den.aspects.nc-sa = {
          name = "nc-sub";
          nixos = kp "nc-sub-a";
        };
        den.aspects.nc-sb = {
          name = "nc-sub";
          nixos = kp "nc-sub-b";
        };
        den.aspects.nc-rep = {
          name = replacementName;
          nixos = kp "nc-sub-r";
        };
        den.aspects.igloo.includes = order den;
        den.aspects.igloo.meta.handleWith = [
          (
            (den.lib.aspects.fx.constraints.substitute den.aspects.nc-sb den.aspects.nc-rep)
            // lib.optionalAttrs pinDefinition {
              refDefPos = den.aspects.nc-sb.meta.__defPos;
            }
          )
        ];
      }
    );
  # Two separately written literals, identical bodies: two declarations.
  l1 = {
    name = "nc-tools";
    nixos = kp "nc-from-tools";
  };
  l2 = {
    name = "nc-tools";
    nixos = kp "nc-from-tools";
  };

  cell =
    mod: check:
    denTest (
      { den, igloo, ... }@args:
      {
        imports = [ (mod args) ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.igloo.users.pingu = { };
        expr = ours igloo;
      }
      // check
    );
  throws = msg: {
    expectedError = {
      type = "ThrownError";
      inherit msg;
    };
  };
  gives = expected: { inherit expected; };

  toplevel =
    order:
    { den, ... }:
    {
      den.aspects.nc-qa = qa;
      den.aspects.nc-qb = qb;
      den.aspects.igloo.includes = order den;
    };
  attrName =
    order:
    { den, ... }:
    {
      den.aspects.nc-s.nixos = kp "nc-from-s";
      den.aspects.nc-t = t;
      den.aspects.igloo.includes = order den;
    };

  mkFi = v: {
    name = "nc-fi";
    nixos = kp v;
  };
  fnProbe =
    order:
    cell (
      { den, ... }:
      {
        den.aspects.nc-fx =
          { host, ... }:
          {
            name = "nc-fm";
            nixos = kp "nc-fx";
          };
        den.aspects.nc-fy =
          { host, ... }:
          {
            name = "nc-fm";
            nixos = kp "nc-fy";
          };
        den.aspects.nc-lit = {
          name = "nc-fm";
          nixos = kp "nc-lit";
        };
        den.aspects.igloo.includes = order den;
      }
    );
  factoryProbe =
    order:
    cell (
      { den, ... }:
      {
        den.aspects.nc-fi1 = mkFi "nc-fi-1";
        den.aspects.nc-fi2 = mkFi "nc-fi-2";
        den.aspects.igloo.includes = order den;
      }
    );
in
{
  flake.tests.aspect-name-collision = {

    test-toplevel-same-name-throws = cell (toplevel (den: [
      den.aspects.nc-qa
      den.aspects.nc-qb
    ])) (throws (collision "nc-q" (named qa) (named qb)));

    test-toplevel-same-name-reversed-throws = cell (toplevel (den: [
      den.aspects.nc-qb
      den.aspects.nc-qa
    ])) (throws (collision "nc-q" (named qb) (named qa)));

    # A `name` equal to another aspect's attribute name.
    test-name-equals-attribute-throws = cell (attrName (den: [
      den.aspects.nc-s
      den.aspects.nc-t
    ])) (throws (collision "nc-s" "the attribute nc-s (no explicit name)" (named t)));

    test-name-equals-attribute-reversed-throws = cell (attrName (den: [
      den.aspects.nc-t
      den.aspects.nc-s
    ])) (throws (collision "nc-s" (named t) "the attribute nc-s (no explicit name)"));

    # A nested aspect renamed to its sibling's attribute name.
    test-nested-attribute-collision-throws = cell (
      { den, ... }:
      {
        den.aspects.nc-g.x.nixos = kp "nc-from-gx";
        den.aspects.nc-g.y = gy;
        den.aspects.igloo.includes = [
          den.aspects.nc-g.x
          den.aspects.nc-g.y
        ];
      }
    ) (throws (collision "nc-g/x" "the attribute nc-g/x (no explicit name)" (named gy)));

    test-nested-attribute-collision-reversed-throws = cell (
      { den, ... }:
      {
        den.aspects.nc-g.x.nixos = kp "nc-from-gx";
        den.aspects.nc-g.y = gy;
        den.aspects.igloo.includes = [
          den.aspects.nc-g.y
          den.aspects.nc-g.x
        ];
      }
    ) (throws (collision "nc-g/x" (named gy) "the attribute nc-g/x (no explicit name)"));

    # Two nested siblings renamed to one name.
    test-nested-renamed-siblings-throw = cell (
      { den, ... }:
      {
        den.aspects.nc-h.v = hv;
        den.aspects.nc-h.w = hw;
        den.aspects.igloo.includes = [
          den.aspects.nc-h.w
          den.aspects.nc-h.v
        ];
      }
    ) (throws (collision "nc-h/nc-dup" (named hw) (named hv)));

    test-nested-renamed-siblings-reversed-throw = cell (
      { den, ... }:
      {
        den.aspects.nc-h.v = hv;
        den.aspects.nc-h.w = hw;
        den.aspects.igloo.includes = [
          den.aspects.nc-h.v
          den.aspects.nc-h.w
        ];
      }
    ) (throws (collision "nc-h/nc-dup" (named hv) (named hw)));

    # Identical copies are still two declarations, in either order.
    test-identical-literals-throw = cell (
      { den, ... }:
      {
        den.aspects.igloo.includes = [
          l1
          l2
        ];
      }
    ) (throws (collision "igloo/nc-tools" (named l1) (named l2)));

    test-identical-literals-reversed-throw = cell (
      { den, ... }:
      {
        den.aspects.igloo.includes = [
          l2
          l1
        ];
      }
    ) (throws (collision "igloo/nc-tools" (named l2) (named l1)));

    # An excluded aspect makes no claim, whichever is included first.
    test-excluded-claimant-no-throw = excludedB (den: [
      den.aspects.nc-ra
      den.aspects.nc-rb
    ]) (gives [ "nc-from-ra" ]);

    test-excluded-claimant-reversed-no-throw = excludedB (den: [
      den.aspects.nc-rb
      den.aspects.nc-ra
    ]) (gives [ "nc-from-ra" ]);

    # A nested `name` defined twice is reported at the definition that wins,
    # not at a lower-priority one listed after it.
    test-nested-overridden-name-reports-winner = cell (
      { den, ... }:
      {
        imports = [
          { den.aspects.nc-m.y = my; }
          { den.aspects.nc-m.y.name = lib.mkDefault "nc-mx"; }
        ];
        den.aspects.nc-m.nc-mx.nixos = kp "nc-from-mx";
        den.aspects.igloo.includes = [
          den.aspects.nc-m.nc-mx
          den.aspects.nc-m.y
        ];
      }
    ) (throws (collision "nc-m/nc-mx" "the attribute nc-m/nc-mx (no explicit name)" (named my)));

    # A substituted aspect makes no claim, whichever is included first.
    test-substituted-claimant-no-throw =
      substituted
        {
          order = den: [
            den.aspects.nc-sa
            den.aspects.nc-sb
          ];
          replacementName = "nc-rep";
        }
        (gives [
          "nc-sub-a"
          "nc-sub-r"
        ]);

    test-substituted-claimant-reversed-no-throw =
      substituted
        {
          order = den: [
            den.aspects.nc-sb
            den.aspects.nc-sa
          ];
          replacementName = "nc-rep";
        }
        (gives [
          "nc-sub-a"
          "nc-sub-r"
        ]);

    # A replacement carrying the substituted aspect's own identity is not
    # substituted again.
    test-substitute-same-identity-replacement = substituted {
      order = den: [ den.aspects.nc-sb ];
      replacementName = "nc-sub";
    } (gives [ ]);

    # Unpinned, the constraint matches the replacement by identity too; the
    # walk must still not substitute it again.
    test-substitute-same-identity-replacement-unpinned = substituted {
      order = den: [ den.aspects.nc-sb ];
      replacementName = "nc-sub";
      pinDefinition = false;
    } (gives [ ]);

    # One declaration reached directly, twice, through a parent, and through a
    # top-level and a nested alias, stays one aspect.
    test-same-declaration-repeats = cell (
      { den, ... }:
      {
        den.aspects.nc-a = {
          name = "nc-named";
          nixos = kp "nc-from-a";
        };
        den.aspects.nc-grp.al = den.aspects.nc-a;
        den.aspects.nc-al2 = den.aspects.nc-a;
        den.aspects.nc-p.includes = [ den.aspects.nc-a ];
        den.aspects.igloo.includes = [
          den.aspects.nc-a
          den.aspects.nc-a
          den.aspects.nc-grp.al
          den.aspects.nc-al2
          den.aspects.nc-p
        ];
      }
    ) (gives [ "nc-from-a" ]);

    # An explicit name equal to the aspect's own attribute name, top-level and
    # nested, reached directly and through aliases.
    test-self-named-repeats =
      cell
        (
          { den, ... }:
          {
            den.aspects.nc-self = {
              name = "nc-self";
              nixos = kp "nc-from-self";
            };
            den.aspects.nc-k.z = {
              name = "z";
              nixos = kp "nc-from-kz";
            };
            den.aspects.nc-self-al = den.aspects.nc-self;
            den.aspects.nc-grp2.al = den.aspects.nc-self;
            den.aspects.nc-k.zal = den.aspects.nc-k.z;
            den.aspects.igloo.includes = [
              den.aspects.nc-self
              den.aspects.nc-self-al
              den.aspects.nc-grp2.al
              den.aspects.nc-k.z
              den.aspects.nc-k.zal
              den.aspects.nc-k.z
            ];
          }
        )
        (gives [
          "nc-from-kz"
          "nc-from-self"
        ]);

    # One name under two different parents is two identities.
    test-separate-parents-keep-both =
      cell
        (
          { den, ... }:
          {
            den.aspects.nc-pa.includes = [
              {
                name = "nc-shared";
                nixos = kp "nc-from-pa";
              }
            ];
            den.aspects.nc-pb.includes = [
              {
                name = "nc-shared";
                nixos = kp "nc-from-pb";
              }
            ];
            den.aspects.igloo.includes = [
              den.aspects.nc-pa
              den.aspects.nc-pb
            ];
          }
        )
        (gives [
          "nc-from-pa"
          "nc-from-pb"
        ]);

    # One name in two user scopes, from two different aspects.
    test-separate-user-scopes-keep-both = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.igloo.users.pingu = { };
        den.aspects.nc-ua = {
          name = "nc-u";
          user.description = "nc-from-ua";
        };
        den.aspects.nc-ub = {
          name = "nc-u";
          user.description = "nc-from-ub";
        };
        den.aspects.tux.includes = [ den.aspects.nc-ua ];
        den.aspects.pingu.includes = [ den.aspects.nc-ub ];
        expr = [
          igloo.users.users.tux.description
          igloo.users.users.pingu.description
        ];
        expected = [
          "nc-from-ua"
          "nc-from-ub"
        ];
      }
    );

    # One parametric declaration fired in each user's context.
    test-contextual-instances-keep-both =
      cell
        (
          { den, ... }:
          {
            den.default.includes = [
              (
                { user, ... }:
                {
                  name = "nc-ctx";
                  nixos = kp "nc-ctx-${user.userName}";
                }
              )
            ];
          }
        )
        (gives [
          "nc-ctx-pingu"
          "nc-ctx-tux"
        ]);

    # Control: the same two aspects without a `name` are both kept.
    test-no-name-keeps-both =
      cell
        (
          { den, ... }:
          {
            den.aspects.nc-qa.nixos = kp "nc-from-qa";
            den.aspects.nc-qb.nixos = kp "nc-from-qb";
            den.aspects.igloo.includes = [
              den.aspects.nc-qa
              den.aspects.nc-qb
            ];
          }
        )
        (gives [
          "nc-from-qa"
          "nc-from-qb"
        ]);

    # One `name` written in a factory body is one source position, so two
    # calls cannot be told apart without comparing their bodies: the first
    # stays and the second is dropped, as before.
    test-factory-calls-first-wins = cell (
      { den, ... }:
      let
        mk = v: {
          name = "nc-fac";
          nixos = kp v;
        };
      in
      {
        den.aspects.igloo.includes = [
          (mk "nc-fac-1")
          (mk "nc-fac-2")
        ];
      }
    ) (gives [ "nc-fac-1" ]);

    # Regression probe for the structured-identity follow-up, NOT a fix: two
    # distinct aspects declared from one factory share the factory's `name`
    # position, so this patch cannot tell them apart and the one included
    # first still wins silently. Pinned in both orders as today's behaviour.
    test-factory-distinct-instances-first-wins = factoryProbe (den: [
      den.aspects.nc-fi1
      den.aspects.nc-fi2
    ]) (gives [ "nc-fi-1" ]);

    test-factory-distinct-instances-reversed-first-wins = factoryProbe (den: [
      den.aspects.nc-fi2
      den.aspects.nc-fi1
    ]) (gives [ "nc-fi-2" ]);

    # Regression probes for the structured-identity follow-up, NOT a fix: a
    # function-valued aspect's `name` never reaches this check, so a function
    # and a literal, or two functions, sharing a name still keep the first one
    # included silently. Pinned in both orders as today's behaviour.
    test-function-vs-literal-first-wins = fnProbe (den: [
      den.aspects.nc-fx
      den.aspects.nc-lit
    ]) (gives [ "nc-fx" ]);

    test-function-vs-literal-reversed-first-wins = fnProbe (den: [
      den.aspects.nc-lit
      den.aspects.nc-fx
    ]) (gives [ "nc-lit" ]);

    test-two-functions-first-wins = fnProbe (den: [
      den.aspects.nc-fx
      den.aspects.nc-fy
    ]) (gives [ "nc-fx" ]);

    test-two-functions-reversed-first-wins = fnProbe (den: [
      den.aspects.nc-fy
      den.aspects.nc-fx
    ]) (gives [ "nc-fy" ]);
  };
}
