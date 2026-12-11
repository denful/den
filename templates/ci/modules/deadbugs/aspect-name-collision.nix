{ denTest, lib, ... }:
let
  # Two different aspects claiming one explicit `name` in one scope used to
  # keep whichever was included first and drop the other without a word.
  # They now throw, naming the identity and both declarations. The same
  # declaration reached twice, or through an alias, is still one aspect.
  #
  # An aspect in a registry (`den.aspects`, at any depth) is named by its key,
  # so a `name` written there that differs from the key throws where it's
  # declared, and two registry entries can't claim one identity. Collisions
  # remain possible only between inline aspects (`{ name = …; }` in includes).
  ours = igloo: lib.sort lib.lessThan (builtins.filter (lib.hasPrefix "nc-") igloo.boot.kernelParams);
  kp = v: { boot.kernelParams = [ v ]; };

  posOf =
    v:
    let
      p = builtins.unsafeGetAttrPos "name" v;
    in
    "${toString p.file}:${toString p.line}:${toString p.column}";
  named = v: "the `name` at ${posOf v}";
  # The declaration-time error for a registry entry whose `name` isn't its key.
  renamed =
    where: n:
    throws (
      lib.escapeRegex "den: aspect `${where}` sets name = \"${n}\", but an aspect in a registry is named by its attribute."
    );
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
        den.aspects.nc-ra.nixos = kp "nc-from-ra";
        den.aspects.nc-rb.nixos = kp "nc-from-rb";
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
        den.aspects.nc-sa.nixos = kp "nc-sub-a";
        # Named by its key, so it carries the declaration position the pin reads.
        den.aspects.nc-sb = {
          name = "nc-sb";
          nixos = kp "nc-sub-b";
        };
        den.aspects.igloo.includes = order den;
        den.aspects.igloo.meta.handleWith = [
          (
            # Inline, so the replacement can carry the substituted aspect's identity.
            (den.lib.aspects.fx.constraints.substitute den.aspects.nc-sb {
              name = replacementName;
              nixos = kp "nc-sub-r";
            })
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
        den.aspects.nc-lit.nixos = kp "nc-lit";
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
    ])) (renamed "den.aspects.nc-qa" "nc-q");

    test-toplevel-same-name-reversed-throws = cell (toplevel (den: [
      den.aspects.nc-qb
      den.aspects.nc-qa
    ])) (renamed "den.aspects.nc-qb" "nc-q");

    # A `name` equal to another aspect's attribute name.
    test-name-equals-attribute-throws = cell (attrName (den: [
      den.aspects.nc-s
      den.aspects.nc-t
    ])) (renamed "den.aspects.nc-t" "nc-s");

    test-name-equals-attribute-reversed-throws = cell (attrName (den: [
      den.aspects.nc-t
      den.aspects.nc-s
    ])) (renamed "den.aspects.nc-t" "nc-s");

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
    ) (renamed "den.aspects.nc-g.y" "x");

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
    ) (renamed "den.aspects.nc-g.y" "x");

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
    ) (renamed "den.aspects.nc-h.w" "nc-dup");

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
    ) (renamed "den.aspects.nc-h.v" "nc-dup");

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
    ) (renamed "den.aspects.nc-m.y" "nc-mx");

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

    # A registry entry can't share another's identity any more, so the
    # replacement carrying the substituted aspect's identity is an inline one.
    # Pinned to the substituted declaration's position, the inline replacement
    # is a different declaration and is kept (unchanged from before; the
    # unpinned case below matches it by identity and drops it).
    test-substitute-same-identity-replacement = substituted {
      order = den: [ den.aspects.nc-sb ];
      replacementName = "nc-sb";
    } (gives [ "nc-sub-r" ]);

    # Unpinned, the constraint matches the replacement by identity too; the
    # walk must still not substitute it again.
    test-substitute-same-identity-replacement-unpinned = substituted {
      order = den: [ den.aspects.nc-sb ];
      replacementName = "nc-sb";
      pinDefinition = false;
    } (gives [ ]);

    # One declaration reached directly, twice, through a parent, and through a
    # top-level and a nested alias, stays one aspect.
    test-same-declaration-repeats = cell (
      { den, ... }:
      {
        den.aspects.nc-a = {
          name = "nc-a";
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
        den.aspects.tux.includes = [
          {
            name = "nc-u";
            user.description = "nc-from-ua";
          }
        ];
        den.aspects.pingu.includes = [
          {
            name = "nc-u";
            user.description = "nc-from-ub";
          }
        ];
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

    # A factory value assigned to a registry key can't bring its own `name`:
    # it reads as written on the entry. (Two such entries used to share the
    # factory's name, and the one included first won silently.)
    test-factory-value-at-key-throws = factoryProbe (den: [
      den.aspects.nc-fi1
      den.aspects.nc-fi2
    ]) (renamed "den.aspects.nc-fi1" "nc-fi");

    test-factory-value-at-key-reversed-throws = factoryProbe (den: [
      den.aspects.nc-fi2
      den.aspects.nc-fi1
    ]) (renamed "den.aspects.nc-fi2" "nc-fi");

    # A literal entry is named by its key, so it no longer shares a function's
    # returned name: both are kept. Two functions returning one name still
    # share it (a returned name isn't checked), so the first included wins, as
    # before: a probe for the structured-identity follow-up, NOT a fix.
    test-function-vs-literal-both-kept =
      fnProbe
        (den: [
          den.aspects.nc-fx
          den.aspects.nc-lit
        ])
        (gives [
          "nc-fx"
          "nc-lit"
        ]);

    test-function-vs-literal-reversed-both-kept =
      fnProbe
        (den: [
          den.aspects.nc-lit
          den.aspects.nc-fx
        ])
        (gives [
          "nc-fx"
          "nc-lit"
        ]);

    test-two-functions-first-wins = fnProbe (den: [
      den.aspects.nc-fx
      den.aspects.nc-fy
    ]) (gives [ "nc-fx" ]);

    test-two-functions-reversed-first-wins = fnProbe (den: [
      den.aspects.nc-fy
      den.aspects.nc-fx
    ]) (gives [ "nc-fy" ]);

    # A parametric registry entry may return its own `name` (a per-instance
    # label); only a name written on the entry itself is checked.
    test-parametric-entry-returned-name = cell (
      { den, ... }:
      {
        den.aspects.nc-par =
          { host, ... }:
          {
            name = "nc-par(${host.name})";
            nixos = kp "nc-from-par";
          };
        den.aspects.igloo.includes = [ den.aspects.nc-par ];
      }
    ) (gives [ "nc-from-par" ]);
  };
}
