# #814: a nested-key alias (`den.aspects.xx.yy = den.aspects.a1.c`) is its own
# node, so hasAspect, excludes and policy see `xx.yy.k` and `a1.c.k` as two
# positions. The class content under it is a1.c's own definitions, carried: each
# definition keeps the position it was first merged at, and is applied once
# however many positions reach it. Definitions written at the alias are the
# alias's own and stay, whichever path is included first. Reached through both,
# a carried definition is applied where its original position puts it.
#
# Root-level aliases (`den.aspects.xx = den.aspects.a1.c`) carry the original's
# identity and are pinned here unchanged; moving them to the same rule is
# separate work.
{ denTest, lib, ... }:
let
  kp = tag: { nixos.boot.kernelParams = [ "nac-${tag}" ]; };
  ours = cfg: builtins.filter (lib.hasPrefix "nac-") cfg.boot.kernelParams;
  b = v: if v then "T" else "f";

  base = {
    den.aspects.a1.c = kp "c" // {
      k = kp "k";
    };
  };
  nestedAlias =
    { den, ... }:
    {
      den.aspects.xx.yy = den.aspects.a1.c;
    };
  rootAlias =
    { den, ... }:
    {
      den.aspects.xx = den.aspects.a1.c;
    };
  extK = {
    den.aspects.xx.yy.k = kp "k-extra";
  };

  # A host including `incl den`, reading `read` from the evaluation.
  cell =
    mods: incl: read: expected:
    denTest (
      { den, igloo, ... }@args:
      {
        imports = [
          { den.hosts.x86_64-linux.igloo.users.tux = { }; }
        ]
        ++ mods;
        den.aspects.igloo.includes = incl den;
        expr = read args;
        inherit expected;
      }
    );
  kps = { igloo, ... }: ours igloo;
  ab = den: [
    den.aspects.a1.c.k
    den.aspects.xx.yy.k
  ];
  ba = den: [
    den.aspects.xx.yy.k
    den.aspects.a1.c.k
  ];

  markers = {
    den.aspects.p1 = kp "p1";
    den.aspects.p2 = kp "p2";
    den.aspects.p3 = kp "p3";
  };
  nsFix =
    { den, ... }:
    {
      den.ful.ns.a1.c.k = kp "nsk";
      den.aspects.ns.a1.c.k = kp "lock";
      den.aspects.xx.yy = den.ful.ns.a1.c;
    };
  toHosts =
    mods: provided: expected:
    denTest (
      { den, igloo, ... }:
      {
        imports = [
          {
            den.hosts.x86_64-linux.igloo.users.tux = { };
            den.schema.host.includes = [ den.batteries.mutual-provider ];
          }
          base
          nestedAlias
        ]
        ++ mods;
        den.aspects.relay.provides.to-hosts = provided den;
        den.aspects.tux.includes = [ den.aspects.relay ];
        expr = ours igloo;
        inherit expected;
      }
    );
  usersTwo = {
    den.hosts.x86_64-linux.igloo.users.pingu = { };
  };
  shared = {
    den.aspects.shared = kp "shared";
  };
  polDef =
    { den, ... }:
    {
      den.schema.user.classes = [ "homeManager" ];
      den.policies.o814-pol =
        { host, user, ... }:
        [
          (den.lib.policy.include {
            homeManager.home.sessionPath = [ "nac-pol" ];
          })
        ];
      den.aspects.a1.c.k.includes = [ den.policies.o814-pol ];
    };
  hmPol =
    { igloo, ... }:
    {
      kp = ours igloo;
      pol = builtins.filter (lib.hasPrefix "nac-") igloo.home-manager.users.tux.home.sessionPath;
    };
  # Class-module (late) hasAspect, read where the content lands.
  lateReader =
    { den, ... }:
    {
      den.aspects.reader.nixos =
        { host, ... }:
        {
          environment.etc."o814-orig".text = b (host.hasAspect den.aspects.a1.c.k);
          environment.etc."o814-alias".text = b (host.hasAspect den.aspects.xx.yy.k);
        };
    };
  lateRead =
    { igloo, ... }:
    {
      kp = ours igloo;
      orig = igloo.environment.etc."o814-orig".text;
      alias = igloo.environment.etc."o814-alias".text;
    };
  walkHas =
    { den, igloo, ... }:
    {
      kp = ours igloo;
      orig = den.hosts.x86_64-linux.igloo.hasAspect den.aspects.a1.c.k;
      alias = den.hosts.x86_64-linux.igloo.hasAspect den.aspects.xx.yy.k;
    };
in
{
  flake.tests.nested-alias-definition-origin = {

    # The issue: one definition, two positions, applied once in either order.
    test-plain-orig-then-alias = cell [ base nestedAlias ] ab kps [ "nac-k" ];
    test-plain-alias-then-orig = cell [ base nestedAlias ] ba kps [ "nac-k" ];
    test-alias-only = cell [ base nestedAlias ] (den: [ den.aspects.xx.yy.k ]) kps [ "nac-k" ];
    test-orig-only = cell [ base nestedAlias ] (den: [ den.aspects.a1.c.k ]) kps [ "nac-k" ];
    # The aliased node's own class content, not only its children's.
    test-parent-both = cell [ base nestedAlias ] (den: [
      den.aspects.a1.c
      den.aspects.xx.yy
    ]) kps [ "nac-c" ];
    test-same-path-twice = cell [ base ] (den: [
      den.aspects.a1.c.k
      den.aspects.a1.c.k
    ]) kps [ "nac-k" ];
    # A `lines` option doubles visibly when a definition is applied twice.
    test-lines-once = cell [
      { den.aspects.a1.c.k.nixos.environment.etc.o814.text = "line"; }
      nestedAlias
    ] ab ({ igloo, ... }: igloo.environment.etc.o814.text) "line";

    # Definitions written at the alias are its own: kept, in either order. With
    # the original included first this matches an independent aspect (control).
    test-ext-child-orig-first = cell [ base nestedAlias extK ] ab kps [
      "nac-k-extra"
      "nac-k"
    ];
    test-ext-child-alias-first = cell [ base nestedAlias extK ] ba kps [
      "nac-k"
      "nac-k-extra"
    ];
    test-ext-child-independent-control =
      cell
        [
          base
          { den.aspects.solo = kp "k-extra"; }
        ]
        (den: [
          den.aspects.a1.c.k
          den.aspects.solo
        ])
        kps
        [
          "nac-k-extra"
          "nac-k"
        ];
    test-ext-parent-orig-first =
      cell
        [
          base
          nestedAlias
          { den.aspects.xx.yy = kp "extra"; }
        ]
        (den: [
          den.aspects.a1.c
          den.aspects.xx.yy
        ])
        kps
        [
          "nac-extra"
          "nac-c"
        ];
    test-ext-parent-alias-first =
      cell
        [
          base
          nestedAlias
          { den.aspects.xx.yy = kp "extra"; }
        ]
        (den: [
          den.aspects.xx.yy
          den.aspects.a1.c
        ])
        kps
        [
          "nac-c"
          "nac-extra"
        ];
    test-ext-mkmerge-orig-first =
      cell
        [
          base
          (
            { den, ... }:
            {
              den.aspects.xx.yy = lib.mkMerge [
                den.aspects.a1.c
                (kp "mm")
              ];
            }
          )
        ]
        (den: [
          den.aspects.a1.c
          den.aspects.xx.yy
        ])
        kps
        [
          "nac-mm"
          "nac-c"
        ];
    # A key the alias adds beside one the original has: both, each its own.
    test-ext-sibling-collides =
      cell
        [
          base
          nestedAlias
          { den.aspects.a1.c.other = kp "c-other"; }
          { den.aspects.xx.yy.other = kp "yy-other"; }
        ]
        (den: [
          den.aspects.a1.c.other
          den.aspects.xx.yy.other
        ])
        kps
        [
          "nac-yy-other"
          "nac-c-other"
        ];
    # An alias extended beside a child still carries that child once.
    test-ext-sibling-child-once =
      cell
        [
          base
          nestedAlias
          { den.aspects.xx.yy.other = kp "yy-other"; }
        ]
        ab
        kps
        [
          "nac-k"
        ];
    test-ext-sibling-provides-once =
      cell
        [
          nestedAlias
          { den.aspects.a1.c.k._.pp = kp "prov"; }
          { den.aspects.xx.yy.other = kp "yy-other"; }
        ]
        (den: [
          den.aspects.a1.c.k._.pp
          den.aspects.xx.yy.k._.pp
        ])
        kps
        [ "nac-prov" ];
    test-ext-sibling-fresh-is-positional =
      cell
        [
          base
          nestedAlias
          { den.aspects.xx.yy.other = kp "yy-other"; }
        ]
        (den: [
          den.aspects.xx.yy.other
        ])
        (
          { den, igloo, ... }:
          {
            kp = ours igloo;
            chain = den.aspects.xx.yy.other.__aspectChain;
          }
        )
        {
          kp = [ "nac-yy-other" ];
          chain = [
            "xx"
            "yy"
            "other"
          ];
        };

    # `//` over an aspect value replaces a key of the wrapper but not its
    # definitions, which are what a re-merge reads, so "over" is not applied
    # (before this change it was not either, and c came twice).
    test-ext-override-orig-first =
      cell
        [
          base
          (
            { den, ... }:
            {
              den.aspects.xx.yy = den.aspects.a1.c // kp "over";
            }
          )
        ]
        (den: [
          den.aspects.a1.c
          den.aspects.xx.yy
        ])
        kps
        [ "nac-c" ];
    # Two aliases merged at one key: each original's content, once.
    test-two-originals-one-key =
      cell
        [
          base
          {
            den.aspects.b1.d = kp "d" // {
              k = kp "dk";
            };
          }
          nestedAlias
          (
            { den, ... }:
            {
              den.aspects.xx.yy = den.aspects.b1.d;
            }
          )
        ]
        (den: [
          den.aspects.xx.yy
          den.aspects.xx.yy.k
          den.aspects.a1.c.k
          den.aspects.b1.d.k
          den.aspects.a1.c
          den.aspects.b1.d
        ])
        kps
        [
          "nac-d"
          "nac-c"
          "nac-dk"
          "nac-k"
        ];
    # An alias between siblings of one nested aspect.
    test-sibling-alias-in-nested =
      cell
        [
          { den.aspects.xx.yy.c = kp "yc"; }
          (
            { den, ... }:
            {
              den.aspects.xx.yy.b = den.aspects.xx.yy.c;
            }
          )
        ]
        (den: [
          den.aspects.xx.yy.b
          den.aspects.xx.yy.c
        ])
        kps
        [ "nac-yc" ];
    test-sibling-alias-in-nested-extended =
      cell
        [
          { den.aspects.xx.yy.c = kp "yc"; }
          (
            { den, ... }:
            {
              den.aspects.xx.yy.b = den.aspects.xx.yy.c;
            }
          )
          { den.aspects.xx.yy.b.k = kp "bk"; }
        ]
        (den: [ den.aspects.xx.yy.b.k ])
        (
          { den, igloo, ... }:
          {
            kp = ours igloo;
            chain = den.aspects.xx.yy.b.k.__aspectChain;
          }
        )
        {
          kp = [ "nac-bk" ];
          chain = [
            "xx"
            "yy"
            "b"
            "k"
          ];
        };

    # Equal values are still separate definitions; so are two from one file.
    test-equal-value-at-alias-kept =
      cell
        [
          base
          nestedAlias
          { den.aspects.xx.yy.k = kp "k"; }
        ]
        ab
        kps
        [
          "nac-k"
          "nac-k"
        ];
    test-equal-value-one-file-kept =
      cell
        [
          nestedAlias
          {
            den.aspects.a1.c.k = kp "k";
            den.aspects.xx.yy.k = kp "k";
          }
        ]
        ab
        kps
        [
          "nac-k"
          "nac-k"
        ];
    # The original's own two definitions stay two, reached either way.
    test-orig-two-files =
      cell
        [
          base
          nestedAlias
          { den.aspects.a1.c.k.nixos.boot.kernelParams = [ "nac-k2" ]; }
        ]
        ab
        kps
        [
          "nac-k2"
          "nac-k"
        ];

    # Several aliases, chained and side by side, each extended.
    test-chained-aliases =
      cell
        [
          base
          nestedAlias
          (
            { den, ... }:
            {
              den.aspects.zz.ww = den.aspects.xx.yy;
            }
          )
        ]
        (den: [
          den.aspects.zz.ww.k
          den.aspects.a1.c.k
          den.aspects.xx.yy.k
        ])
        kps
        [ "nac-k" ];
    test-chained-aliases-extended =
      cell
        [
          base
          nestedAlias
          extK
          (
            { den, ... }:
            {
              den.aspects.zz.ww = den.aspects.xx.yy;
            }
          )
          { den.aspects.zz.ww.k = kp "k-zz"; }
        ]
        (den: [
          den.aspects.zz.ww.k
          den.aspects.a1.c.k
          den.aspects.xx.yy.k
        ])
        kps
        [
          "nac-k"
          "nac-k-zz"
          "nac-k-extra"
        ];
    test-sibling-aliases =
      cell
        [
          base
          nestedAlias
          (
            { den, ... }:
            {
              den.aspects.pp.qq = den.aspects.a1.c;
            }
          )
          { den.aspects.pp.qq.k = kp "k-qq"; }
        ]
        (den: [
          den.aspects.pp.qq.k
          den.aspects.xx.yy.k
          den.aspects.a1.c.k
        ])
        kps
        [
          "nac-k"
          "nac-k-qq"
        ];

    # Depth: a deep original, a deep alias, and a grandchild.
    test-deep-orig-deep-alias-extended =
      cell
        [
          { den.aspects.a1.a2.a3.c.k = kp "k"; }
          (
            { den, ... }:
            {
              den.aspects.xx.yy.zz = den.aspects.a1.a2.a3.c;
            }
          )
          { den.aspects.xx.yy.zz.k = kp "k-extra"; }
        ]
        (den: [
          den.aspects.a1.a2.a3.c.k
          den.aspects.xx.yy.zz.k
        ])
        kps
        [
          "nac-k-extra"
          "nac-k"
        ];
    test-grandchild =
      cell
        [
          { den.aspects.a1.c.k.g = kp "g"; }
          nestedAlias
        ]
        (den: [
          den.aspects.xx.yy.k.g
          den.aspects.a1.c.k.g
        ])
        kps
        [ "nac-g" ];

    # Exclusion is positional: excluding one path leaves content the other
    # explicitly included path reaches.
    test-exclude-orig-include-alias = cell [
      base
      nestedAlias
      (
        { den, ... }:
        {
          den.aspects.igloo.excludes = [ den.aspects.a1.c.k ];
        }
      )
    ] (den: [ den.aspects.xx.yy.k ]) kps [ "nac-k" ];
    test-exclude-orig-include-both = cell [
      base
      nestedAlias
      (
        { den, ... }:
        {
          den.aspects.igloo.excludes = [ den.aspects.a1.c.k ];
        }
      )
    ] ab kps [ "nac-k" ];
    test-exclude-alias-include-both = cell [
      base
      nestedAlias
      extK
      (
        { den, ... }:
        {
          den.aspects.igloo.excludes = [ den.aspects.xx.yy.k ];
        }
      )
    ] ab kps [ "nac-k" ];
    test-exclude-both = cell [
      base
      nestedAlias
      (
        { den, ... }:
        {
          den.aspects.igloo.excludes = [
            den.aspects.a1.c.k
            den.aspects.xx.yy.k
          ];
        }
      )
    ] ab kps [ ];

    # hasAspect is positional, at walk time and in a class module alike.
    test-hasaspect-alias-only = cell [ base nestedAlias ] (den: [ den.aspects.xx.yy.k ]) walkHas {
      kp = [ "nac-k" ];
      orig = false;
      alias = true;
    };
    test-hasaspect-orig-only = cell [ base nestedAlias ] (den: [ den.aspects.a1.c.k ]) walkHas {
      kp = [ "nac-k" ];
      orig = true;
      alias = false;
    };
    test-hasaspect-both = cell [ base nestedAlias ] ab walkHas {
      kp = [ "nac-k" ];
      orig = true;
      alias = true;
    };
    test-late-hasaspect-alias-only =
      cell [ base nestedAlias lateReader ]
        (den: [
          den.aspects.reader
          den.aspects.xx.yy.k
        ])
        lateRead
        {
          kp = [ "nac-k" ];
          orig = "f";
          alias = "T";
        };
    test-late-hasaspect-orig-only =
      cell [ base nestedAlias lateReader ]
        (den: [
          den.aspects.reader
          den.aspects.a1.c.k
        ])
        lateRead
        {
          kp = [ "nac-k" ];
          orig = "T";
          alias = "f";
        };

    # Context-bearing class content: one instance per user, each once.
    test-ctx-class-per-user =
      cell
        [
          usersTwo
          nestedAlias
          {
            den.aspects.a1.c.k.nixos =
              { user, ... }:
              {
                boot.kernelParams = [ "nac-u-${user.name}" ];
              };
          }
        ]
        ab
        kps
        [
          "nac-u-tux"
          "nac-u-pingu"
        ];
    test-ctx-class-per-user-alias-only =
      cell
        [
          usersTwo
          nestedAlias
          {
            den.aspects.a1.c.k.nixos =
              { user, ... }:
              {
                boot.kernelParams = [ "nac-u-${user.name}" ];
              };
          }
        ]
        (den: [ den.aspects.xx.yy.k ])
        kps
        [
          "nac-u-tux"
          "nac-u-pingu"
        ];
    test-ctx-class-host = cell [
      nestedAlias
      {
        den.aspects.a1.c.k.nixos =
          { host, ... }:
          {
            boot.kernelParams = [ "nac-h-${host.name}" ];
          };
      }
    ] ab kps [ "nac-h-igloo" ];

    # A named include and a policy dedup by their own identity, as before.
    test-named-include-no-drift =
      cell
        [
          base
          shared
          nestedAlias
          (
            { den, ... }:
            {
              den.aspects.a1.c.k.includes = [ den.aspects.shared ];
            }
          )
        ]
        ab
        kps
        [
          "nac-shared"
          "nac-k"
        ];
    test-policy-no-drift = cell [ base polDef nestedAlias ] ab hmPol {
      kp = [ "nac-k" ];
      pol = [ "nac-pol" ];
    };

    # Provides children carry their definitions like any child.
    test-provides-child =
      cell
        [
          nestedAlias
          { den.aspects.a1.c.k._.pp = kp "prov"; }
        ]
        (den: [
          den.aspects.a1.c.k._.pp
          den.aspects.xx.yy.k._.pp
        ])
        kps
        [ "nac-prov" ];
    test-provides-child-alias-only = cell [
      nestedAlias
      { den.aspects.a1.c.k.provides.pp = kp "prov"; }
    ] (den: [ den.aspects.xx.yy.k._.pp ]) kps [ "nac-prov" ];
    test-provides-child-extended =
      cell
        [
          nestedAlias
          { den.aspects.a1.c.k._.pp = kp "prov"; }
          { den.aspects.xx.yy.k._.pp = kp "prov-extra"; }
        ]
        (den: [
          den.aspects.a1.c.k._.pp
          den.aspects.xx.yy.k._.pp
        ])
        kps
        [
          "nac-prov-extra"
          "nac-prov"
        ];

    # Includes are walked as instances at each position: an anonymous or a
    # parametric include keeps its per-position instance, as two calls of
    # one function stay two.
    test-anon-include-alias-only =
      cell
        [
          base
          nestedAlias
          { den.aspects.a1.c.k.includes = [ (kp "anon") ]; }
        ]
        (den: [ den.aspects.xx.yy.k ])
        kps
        [
          "nac-anon"
          "nac-k"
        ];
    test-anon-include-per-position =
      cell
        [
          base
          nestedAlias
          { den.aspects.a1.c.k.includes = [ (kp "anon") ]; }
        ]
        ab
        kps
        [
          "nac-anon"
          "nac-anon"
          "nac-k"
        ];
    test-parametric-include-alias-only =
      cell
        [
          base
          nestedAlias
          {
            den.aspects.a1.c.k.includes = [
              (
                { host, ... }:
                {
                  nixos.boot.kernelParams = [ "nac-p-${host.name}" ];
                }
              )
            ];
          }
        ]
        (den: [ den.aspects.xx.yy.k ])
        kps
        [
          "nac-p-igloo"
          "nac-k"
        ];
    test-parametric-include-per-position =
      cell
        [
          base
          nestedAlias
          {
            den.aspects.a1.c.k.includes = [
              (
                { host, ... }:
                {
                  nixos.boot.kernelParams = [ "nac-p-${host.name}" ];
                }
              )
            ];
          }
        ]
        ab
        kps
        [
          "nac-p-igloo"
          "nac-p-igloo"
          "nac-k"
        ];
    # One factory, two calls: two definitions, though their source matches.
    test-factory-calls-distinct =
      cell
        [
          nestedAlias
          (
            let
              mk = t: kp "f-${t}";
            in
            {
              imports = [
                { den.aspects.a1.c.k = mk "a"; }
                { den.aspects.a1.c.k = mk "b"; }
              ];
            }
          )
        ]
        ab
        kps
        [
          "nac-f-b"
          "nac-f-a"
        ];
    # Two hosts reaching the alias each get their own context.
    test-parametric-distinct-hosts = denTest (
      { den, config, ... }:
      {
        imports = [ nestedAlias ];
        den.hosts.x86_64-linux = {
          igloo.users.tux = { };
          iceberg.users.tux = { };
        };
        den.aspects.a1.c.k.nixos =
          { host, ... }:
          {
            boot.kernelParams = [ "nac-h-${host.name}" ];
          };
        den.aspects.igloo.includes = ab den;
        den.aspects.iceberg.includes = [ den.aspects.xx.yy.k ];
        expr = map (h: ours config.flake.nixosConfigurations.${h}.config) [
          "igloo"
          "iceberg"
        ];
        expected = [
          [ "nac-h-igloo" ]
          [ "nac-h-iceberg" ]
        ];
      }
    );

    # Root aliases are unchanged in this change: the alias carries the
    # original's identity, so the walk keeps one of the two and an extension
    # at the alias is lost when the original is walked first.
    test-root-alias-unchanged-c-first =
      cell
        [
          base
          rootAlias
          { den.aspects.xx = kp "extra"; }
        ]
        (den: [
          den.aspects.a1.c
          den.aspects.xx
        ])
        kps
        [ "nac-c" ];
    test-root-alias-unchanged-xx-first =
      cell
        [
          base
          rootAlias
          { den.aspects.xx = kp "extra"; }
        ]
        (den: [
          den.aspects.xx
          den.aspects.a1.c
        ])
        kps
        [
          "nac-extra"
          "nac-c"
        ];
    # A root aspect's class key assigned another's: both root positions emit it, as before.
    test-root-class-alias-unchanged =
      cell
        [
          { den.aspects.bar = kp "bar"; }
          (
            { den, ... }:
            {
              den.aspects.foo.nixos = den.aspects.bar.nixos;
            }
          )
        ]
        (den: [
          den.aspects.foo
          den.aspects.bar
        ])
        kps
        [
          "nac-bar"
          "nac-bar"
        ];
    test-root-alias-unchanged-hasaspect =
      cell [ base rootAlias ] (den: [ den.aspects.xx ])
        (
          { den, igloo, ... }:
          {
            kp = ours igloo;
            orig = den.hosts.x86_64-linux.igloo.hasAspect den.aspects.a1.c;
            alias = den.hosts.x86_64-linux.igloo.hasAspect den.aspects.xx;
          }
        )
        {
          kp = [ "nac-c" ];
          orig = true;
          alias = true;
        };
    # Root-alias follow-up: a nested key aliasing a ROOT aspect carries the
    # root's identity, so with the root walked first the extension is lost.
    test-nested-alias-of-root-unchanged-root-first =
      cell
        [
          { den.aspects.r1 = kp "r1"; }
          (
            { den, ... }:
            {
              den.aspects.xx.yy = den.aspects.r1;
            }
          )
          { den.aspects.xx.yy = kp "yext"; }
        ]
        (den: [
          den.aspects.r1
          den.aspects.xx.yy
        ])
        kps
        [ "nac-r1" ];
    test-nested-alias-of-root-unchanged-alias-first =
      cell
        [
          { den.aspects.r1 = kp "r1"; }
          (
            { den, ... }:
            {
              den.aspects.xx.yy = den.aspects.r1;
            }
          )
          { den.aspects.xx.yy = kp "yext"; }
        ]
        (den: [
          den.aspects.xx.yy
          den.aspects.r1
        ])
        kps
        [
          "nac-yext"
          "nac-r1"
        ];

    # An alias-only include of an original with two per-user definitions:
    # each definition keeps its own index, so neither replaces the other.
    test-alias-only-two-user-defs =
      cell
        [
          usersTwo
          nestedAlias
          {
            den.aspects.a1.c.k.nixos =
              { user, ... }:
              {
                boot.kernelParams = [ "nac-m1-${user.name}" ];
              };
          }
          {
            den.aspects.a1.c.k.nixos =
              { user, ... }:
              {
                boot.kernelParams = [ "nac-m2-${user.name}" ];
              };
          }
        ]
        (den: [ den.aspects.xx.yy.k ])
        kps
        [
          "nac-m2-tux"
          "nac-m2-pingu"
          "nac-m1-tux"
          "nac-m1-pingu"
        ];

    # A namespace's positions repeat local ones: an alias of a namespace aspect
    # stays distinct from the local aspect of the same path. It also does not
    # dedup against the namespace original when both are included: it is
    # applied twice, as before this change, which loses nothing.
    test-namespace-alias-local-first =
      cell [ nsFix ]
        (den: [
          den.aspects.ns.a1.c.k
          den.aspects.xx.yy.k
        ])
        kps
        [
          "nac-nsk"
          "nac-lock"
        ];
    test-namespace-alias-alias-first =
      cell [ nsFix ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.ns.a1.c.k
        ])
        kps
        [
          "nac-lock"
          "nac-nsk"
        ];

    # Order among unrelated includes (p1, p2, p3 read in reverse include
    # order). A plain alias included alone orders as before this change. An
    # extended alias included alone emits in include order (before, it was
    # placed ahead as a multi-definition node). Reached through both paths, a
    # shared definition lands where the original is included, the alias's own
    # where the alias is.
    test-order-plain-alias-only =
      cell [ base nestedAlias markers ]
        (den: [
          den.aspects.p1
          den.aspects.xx.yy.k
          den.aspects.p2
        ])
        kps
        [
          "nac-p2"
          "nac-k"
          "nac-p1"
        ];
    test-order-extended-alias-only =
      cell [ base nestedAlias extK markers ]
        (den: [
          den.aspects.p1
          den.aspects.xx.yy.k
          den.aspects.p2
        ])
        kps
        [
          "nac-p2"
          "nac-k-extra"
          "nac-k"
          "nac-p1"
        ];
    test-order-extended-parent-alias-only =
      cell
        [
          base
          nestedAlias
          { den.aspects.xx.yy = kp "extra"; }
          markers
        ]
        (den: [
          den.aspects.p1
          den.aspects.xx.yy
          den.aspects.p2
        ])
        kps
        [
          "nac-p2"
          "nac-extra"
          "nac-c"
          "nac-p1"
        ];
    test-order-both-alias-earlier =
      cell [ base nestedAlias extK markers ]
        (den: [
          den.aspects.p1
          den.aspects.xx.yy.k
          den.aspects.p2
          den.aspects.a1.c.k
          den.aspects.p3
        ])
        kps
        [
          "nac-p3"
          "nac-k"
          "nac-p2"
          "nac-k-extra"
          "nac-p1"
        ];
    test-order-both-orig-earlier =
      cell [ base nestedAlias extK markers ]
        (den: [
          den.aspects.p1
          den.aspects.a1.c.k
          den.aspects.p2
          den.aspects.xx.yy.k
          den.aspects.p3
        ])
        kps
        [
          "nac-p3"
          "nac-k-extra"
          "nac-p2"
          "nac-k"
          "nac-p1"
        ];

    # Delivery matches modules by their location: a mutual provider's
    # to-hosts reaching content through an alias delivers it.
    test-to-hosts-orig-control = toHosts [ ] (den: { includes = [ den.aspects.a1.c.k ]; }) [ "nac-k" ];
    test-to-hosts-own-control = toHosts [ ] (_: kp "own") [ "nac-own" ];
    test-to-hosts-alias = toHosts [ ] (den: { includes = [ den.aspects.xx.yy.k ]; }) [ "nac-k" ];
    test-to-hosts-own-and-alias =
      toHosts [ ] (den: kp "own" // { includes = [ den.aspects.xx.yy.k ]; })
        [
          "nac-k"
          "nac-own"
        ];
    test-to-hosts-alias-extended = toHosts [ extK ] (den: { includes = [ den.aspects.xx.yy.k ]; }) [
      "nac-k-extra"
      "nac-k"
    ];
    test-to-hosts-alias-parent = toHosts [ ] (den: { includes = [ den.aspects.xx.yy ]; }) [ "nac-c" ];
  };
}
