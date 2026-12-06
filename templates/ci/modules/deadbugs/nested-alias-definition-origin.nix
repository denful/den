# #814: a nested-key alias (`den.aspects.xx.yy = den.aspects.a1.c`) is its own
# node, so hasAspect, excludes and policy see `xx.yy.k` and `a1.c.k` as two
# positions. The class content under it is a1.c's own definitions, carried: each
# definition keeps the position it was first merged at, and reached through
# both positions is applied once, where its original position puts it. Inside a
# parent fanned per user, alias and original both included apply shared content
# twice, as before this change. Definitions written at the alias are the
# alias's own and stay, whichever path is included first. Where a carried
# definition cannot safely meet its original (a namespace, or another node
# emitting under the original's key), it applies beside it: twice, never lost.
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
  srt = l: lib.sort (a: b: a < b) l;
  # Every definition once, whatever order: sorted.
  sortedCell =
    mods: incl: expected:
    denTest (
      { den, igloo, ... }:
      {
        imports = [
          {
            den.hosts.x86_64-linux.igloo.users = {
              tux = { };
              pingu = { };
            };
          }
        ]
        ++ mods;
        den.aspects.igloo.includes = incl den;
        expr = srt (ours igloo);
        inherit expected;
      }
    );
  uf =
    tag:
    { user, ... }:
    {
      boot.kernelParams = [ "nac-${tag}-${user.name}" ];
    };
  hf =
    tag:
    { host, ... }:
    {
      boot.kernelParams = [ "nac-${tag}-${host.name}" ];
    };
  perUser =
    tags:
    srt (
      lib.concatMap (t: [
        "nac-${t}-pingu"
        "nac-${t}-tux"
      ]) tags
    );
  crossBar = {
    den.aspects.bar.nixos.boot.kernelParams = [ "nac-bar-n" ];
    den.aspects.bar.os.boot.kernelParams = [ "nac-bar-os" ];
  };
  crossFoo =
    { den, ... }:
    {
      den.aspects.foo.nixos = den.aspects.bar.os;
    };
  crossNested =
    { den, ... }:
    {
      den.aspects.f1.f2.nixos = den.aspects.bar.os;
    };
  # Every module key under these aspects in igloo's module graph, counted.
  keyCounts =
    config:
    let
      walk = n: [ n ] ++ lib.concatMap walk (n.imports or [ ]);
    in
    lib.pipe config.flake.nixosConfigurations.igloo.graph [
      (lib.concatMap walk)
      (map (n: n.key))
      (builtins.filter (
        k: builtins.match "[a-z]+@(a1|xx|zz|bar|f1)/?.*" k != null && !(lib.hasInfix ":anon-" k)
      ))
      (builtins.groupBy lib.id)
      (builtins.mapAttrs (_: builtins.length))
    ];
  fanned =
    target:
    { den, ... }:
    {
      den.aspects.par =
        { user, ... }:
        {
          includes = target den;
        };
    };
  par = den: [ den.aspects.par ];
  nsMixed =
    { den, ... }:
    {
      den.ful.ns.a1.c.k.nixos.boot.kernelParams = [ "nac-n1" ];
      imports = [
        { den.aspects.ns.a1.c.k = kp "l1"; }
        { den.aspects.ns.a1.c.k = kp "l2"; }
        { den.aspects.xx.yy = den.ful.ns.a1.c; }
        { den.aspects.xx.yy = den.aspects.ns.a1.c; }
      ];
    };
  nsMixedLocalFirst =
    { den, ... }:
    {
      den.ful.ns.a1.c.k.nixos.boot.kernelParams = [ "nac-n1" ];
      imports = [
        { den.aspects.ns.a1.c.k = kp "l1"; }
        { den.aspects.ns.a1.c.k = kp "l2"; }
        { den.aspects.xx.yy = den.aspects.ns.a1.c; }
        { den.aspects.xx.yy = den.ful.ns.a1.c; }
      ];
    };
  nsLocal =
    { den, ... }:
    {
      den.ful.ns.a1.c.k = kp "n1";
      den.aspects.ns.a1.c.k = kp "l1";
      imports = [ { den.aspects.xx.yy = den.aspects.ns.a1.c; } ];
    };
  # An original with an authored name, and an unrelated sibling whose name
  # is the original's key: the sibling emits under the original's path.
  renamed = {
    den.aspects.a1.c.k = kp "source" // {
      name = "renamed";
    };
    den.aspects.a1.c.other = kp "other" // {
      name = "k";
    };
  };
  siblingNamedK = {
    den.aspects.a1.c.k = kp "source";
    den.aspects.a1.c.other = kp "other" // {
      name = "k";
    };
  };
  classRef =
    { den, ... }:
    {
      den.aspects.xx.yy.k.nixos = den.aspects.a1.c.k.nixos;
    };
  slashSibling =
    { den, ... }:
    {
      den.aspects.a1.c.k = kp "source" // {
        name = "renamed";
      };
      den.aspects.a1."c/k" = kp "other";
      den.aspects.xx.yy.k.nixos = den.aspects.a1.c.k.nixos;
    };
  listMod = tag: { boot.kernelParams = [ "nac-${tag}" ]; };
  listExtended = [
    {
      den.aspects.a1.c.k.nixos = [
        (listMod "a")
        (listMod "b")
      ];
    }
    nestedAlias
    {
      den.aspects.xx.yy.k.nixos = [
        (listMod "x")
        (listMod "y")
      ];
    }
  ];
  braceOrigins =
    { den, ... }:
    {
      den.aspects.a1."c/{left".nixos.boot.kernelParams = [ "nac-left" ];
      den.aspects.a1."c/{right".nixos.boot.kernelParams = [ "nac-right" ];
      den.aspects.xx.yy.k.nixos = den.aspects.a1."c/{left".nixos;
      den.aspects.pp.qq.k.nixos = den.aspects.a1."c/{right".nixos;
    };
  braceNamespace =
    { den, ... }:
    {
      den.ful."roles/{site}".a1.c.left.nixos.boot.kernelParams = [ "nac-left" ];
      den.ful."roles/{site}".a1.c.right.nixos.boot.kernelParams = [ "nac-right" ];
      den.aspects.xx.yy.k.nixos = den.ful."roles/{site}".a1.c.left.nixos;
      den.aspects.pp.qq.k.nixos = den.ful."roles/{site}".a1.c.right.nixos;
    };
  indexSibling =
    { den, ... }:
    {
      den.aspects.a1.c.k = kp "source";
      imports = [ { den.aspects.xx.yy = den.aspects.a1.c; } ];
      den.aspects.xx.yy.k = kp "extension";
      den.aspects.xx.yy."k[1]" = kp "authored";
    };
  nativeSlot =
    { den, ... }:
    {
      den.aspects.a1.c.k.nixos = uf "source";
      den.aspects.xx.yy = lib.mkMerge [
        den.aspects.a1.c
        {
          k.nixos.boot.kernelParams = [ "nac-extension" ];
          "k[0]".nixos.boot.kernelParams = [ "nac-authored" ];
        }
      ];
    };
  targetedPipe =
    { den, ... }:
    {
      den.quirks.items.description = "Items";
      den.aspects.producer.items = [
        "a"
        "b"
      ];
      den.aspects.special.nixos =
        { items, ... }:
        {
          boot.kernelParams = map (item: "nac-${item}") items;
        };
      den.aspects.xx.yy.nixos = den.aspects.special.nixos;
      den.policies.o814-pipes =
        { host, ... }:
        let
          inherit (den.lib.policy) pipe;
        in
        [
          (pipe.from "items" [ (pipe.append "c") ])
          (pipe.from "items" [
            (pipe.filter (_: false))
            (pipe.append "special-only")
            (pipe.to [ den.aspects.special ])
          ])
        ];
      den.default.includes = [ den.policies.o814-pipes ];
    };
  # `special` at the host scope; tux delivers a nested class alias of it to
  # the host from its own scope.
  crossScope =
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.aspects.xx.yy.nixos = den.aspects.special.nixos;
      den.aspects.igloo.includes = [ den.aspects.special ];
      den.schema.host.includes = [ den.batteries.mutual-provider ];
      den.aspects.relay.provides.to-hosts.includes = [ den.aspects.xx.yy ];
      den.aspects.tux.includes = [ den.aspects.relay ];
    };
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
          "nac-k-extra"
          "nac-k"
          "nac-k-zz"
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

    # Two definitions share a module key only when they are one definition.
    # A carried definition is keyed under the class key it was written at
    # (a `nixos` key holding another aspect's `os` content is not that
    # aspect's `nixos`), and the node's own definitions keep the indices
    # their position gives them, so no carried module can take one.
    test-cross-class-root-unchanged =
      sortedCell [ crossBar crossFoo ]
        (den: [
          den.aspects.bar
          den.aspects.foo
        ])
        [
          "nac-bar-n"
          "nac-bar-os"
          "nac-bar-os"
        ];
    test-cross-class-root-foo-first-unchanged =
      sortedCell [ crossBar crossFoo ]
        (den: [
          den.aspects.foo
          den.aspects.bar
        ])
        [
          "nac-bar-n"
          "nac-bar-os"
          "nac-bar-os"
        ];
    test-cross-class-nested =
      sortedCell [ crossBar crossNested ]
        (den: [
          den.aspects.bar
          den.aspects.f1.f2
        ])
        [
          "nac-bar-n"
          "nac-bar-os"
        ];
    test-cross-class-nested-alias-first =
      sortedCell [ crossBar crossNested ]
        (den: [
          den.aspects.f1.f2
          den.aspects.bar
        ])
        [
          "nac-bar-n"
          "nac-bar-os"
        ];
    test-cross-class-nested-only = sortedCell [ crossBar crossNested ] (den: [ den.aspects.f1.f2 ]) [
      "nac-bar-os"
    ];
    test-cross-class-two-carriers =
      sortedCell
        [
          crossBar
          crossNested
          (
            { den, ... }:
            {
              den.aspects.g1.g2.nixos = den.aspects.bar.nixos;
            }
          )
        ]
        (den: [
          den.aspects.f1.f2
          den.aspects.g1.g2
        ])
        [
          "nac-bar-n"
          "nac-bar-os"
        ];
    test-cross-class-per-user-two-carriers =
      sortedCell
        [
          { den.aspects.bar.os = uf "o1"; }
          { den.aspects.bar.os = uf "o2"; }
          { den.aspects.bar.nixos = uf "n1"; }
          { den.aspects.bar.nixos = uf "n2"; }
          (
            { den, ... }:
            {
              den.aspects.f1.f2.nixos = den.aspects.bar.os;
            }
          )
          (
            { den, ... }:
            {
              den.aspects.g1.g2.nixos = den.aspects.bar.nixos;
            }
          )
        ]
        (den: [
          den.aspects.f1.f2
          den.aspects.g1.g2
        ])
        (perUser [
          "n1"
          "n2"
          "o1"
          "o2"
        ]);
    test-own-defs-after-carried-alias-only =
      sortedCell
        [
          base
          nestedAlias
          { den.aspects.xx.yy.k.nixos = uf "e1"; }
          { den.aspects.xx.yy.k.nixos = uf "e2"; }
        ]
        (den: [ den.aspects.xx.yy.k ])
        (
          srt (
            [ "nac-k" ]
            ++ perUser [
              "e1"
              "e2"
            ]
          )
        );
    test-own-defs-before-carried-alias-only =
      sortedCell
        [
          base
          { den.aspects.xx.yy.k.nixos = uf "e1"; }
          { den.aspects.xx.yy.k.nixos = uf "e2"; }
          nestedAlias
        ]
        (den: [ den.aspects.xx.yy.k ])
        (
          srt (
            [ "nac-k" ]
            ++ perUser [
              "e1"
              "e2"
            ]
          )
        );
    test-own-defs-after-carried-both =
      sortedCell
        [
          base
          nestedAlias
          { den.aspects.xx.yy.k.nixos = uf "e1"; }
          { den.aspects.xx.yy.k.nixos = uf "e2"; }
        ]
        ab
        (
          srt (
            [ "nac-k" ]
            ++ perUser [
              "e1"
              "e2"
            ]
          )
        );
    test-own-defs-after-carried-both-ba =
      sortedCell
        [
          base
          nestedAlias
          { den.aspects.xx.yy.k.nixos = uf "e1"; }
          { den.aspects.xx.yy.k.nixos = uf "e2"; }
        ]
        ba
        (
          srt (
            [ "nac-k" ]
            ++ perUser [
              "e1"
              "e2"
            ]
          )
        );
    test-own-host-defs-after-carried =
      sortedCell
        [
          base
          nestedAlias
          { den.aspects.xx.yy.k.nixos = hf "e1"; }
          { den.aspects.xx.yy.k.nixos = hf "e2"; }
        ]
        (den: [ den.aspects.xx.yy.k ])
        [
          "nac-e1-igloo"
          "nac-e2-igloo"
          "nac-k"
        ];
    test-own-host-defs-before-carried =
      sortedCell
        [
          base
          { den.aspects.xx.yy.k.nixos = hf "e1"; }
          { den.aspects.xx.yy.k.nixos = hf "e2"; }
          nestedAlias
        ]
        (den: [ den.aspects.xx.yy.k ])
        [
          "nac-e1-igloo"
          "nac-e2-igloo"
          "nac-k"
        ];
    test-own-host-defs-after-carried-both =
      sortedCell
        [
          base
          nestedAlias
          { den.aspects.xx.yy.k.nixos = hf "e1"; }
          { den.aspects.xx.yy.k.nixos = hf "e2"; }
        ]
        ab
        [
          "nac-e1-igloo"
          "nac-e2-igloo"
          "nac-k"
        ];
    test-own-plain-defs-after-carried =
      sortedCell
        [
          base
          nestedAlias
          { den.aspects.xx.yy.k = kp "e1"; }
          { den.aspects.xx.yy.k = kp "e2"; }
        ]
        (den: [ den.aspects.xx.yy.k ])
        [
          "nac-e1"
          "nac-e2"
          "nac-k"
        ];
    test-provides-and-nested-through-root-alias =
      sortedCell
        [
          {
            den.aspects.a1.x = kp "nx";
            den.aspects.a1.provides.y = kp "py";
          }
          (
            { den, ... }:
            {
              den.aspects.zz.ww = den.aspects.a1;
            }
          )
        ]
        (den: [
          den.aspects.zz.ww.x
          den.aspects.zz.ww.provides.y
          den.aspects.a1.x
          den.aspects.a1.provides.y
        ])
        [
          "nac-nx"
          "nac-py"
        ];
    # Several carried groups and several own definitions on one node.
    test-three-groups =
      sortedCell
        [
          nestedAlias
          { den.aspects.a1.c.k.nixos = uf "o1"; }
          { den.aspects.a1.c.k.nixos = uf "o2"; }
          { den.aspects.bar.os = uf "b1"; }
          { den.aspects.bar.os = uf "b2"; }
          (
            { den, ... }:
            {
              den.aspects.xx.yy.k.nixos = den.aspects.bar.os;
            }
          )
          { den.aspects.xx.yy.k.nixos = uf "e1"; }
          { den.aspects.xx.yy.k.nixos = uf "e2"; }
        ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.a1.c.k
          den.aspects.bar
        ])
        (perUser [
          "b1"
          "b2"
          "e1"
          "e2"
          "o1"
          "o2"
        ]);
    # xx.yy.k emits one module per definition (they name a user), so its sole
    # own definition keeps an index (`[0]`) the chain's carried copy does not
    # know of: e1 applies twice, as on main, rather than risk a key outside
    # the node's own set.
    test-chain-own-defs-each-level =
      sortedCell
        [
          nestedAlias
          { den.aspects.a1.c.k.nixos = uf "o1"; }
          { den.aspects.a1.c.k.nixos = uf "o2"; }
          { den.aspects.xx.yy.k.nixos = uf "e1"; }
          (
            { den, ... }:
            {
              den.aspects.zz.ww = den.aspects.xx.yy;
            }
          )
          { den.aspects.zz.ww.k.nixos = uf "z1"; }
          { den.aspects.zz.ww.k.nixos = uf "z2"; }
        ]
        (den: [
          den.aspects.zz.ww.k
          den.aspects.xx.yy.k
          den.aspects.a1.c.k
        ])
        (perUser [
          "e1"
          "e1"
          "o1"
          "o2"
          "z1"
          "z2"
        ]);
    # One definition carried twice into one node is one definition.
    test-same-definition-carried-twice =
      sortedCell
        [
          nestedAlias
          { den.aspects.a1.c.k.nixos = uf "o1"; }
          { den.aspects.a1.c.k.nixos = uf "o2"; }
          (
            { den, ... }:
            {
              den.aspects.xx.yy.k = den.aspects.a1.c.k;
            }
          )
        ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.a1.c.k
        ])
        (perUser [
          "o1"
          "o2"
        ]);
    # A namespace aspect aliased onto the local path of the same name, beside
    # local definitions and a carried one: all are the local node's.
    test-namespace-same-path-plus-carried =
      sortedCell
        [
          { den.ful.ns.a1.c.k.nixos = uf "n1"; }
          { den.ful.ns.a1.c.k.nixos = uf "n2"; }
          (
            { den, ... }:
            {
              den.aspects.ns.a1.c = den.ful.ns.a1.c;
            }
          )
          { den.aspects.ns.a1.c.k.nixos = uf "l1"; }
          { den.aspects.ns.a1.c.k.nixos = uf "l2"; }
          { den.aspects.bar.os = uf "b1"; }
          (
            { den, ... }:
            {
              den.aspects.ns.a1.c.k.nixos = den.aspects.bar.os;
            }
          )
        ]
        (den: [ den.aspects.ns.a1.c.k ])
        (perUser [
          "b1"
          "l1"
          "l2"
          "n1"
          "n2"
        ]);
    # Carried from there, the group mixes namespace and local definitions
    # and takes neither node's key, so the namespace's n1/n2, also included
    # through their own node, apply twice: the safe side.
    test-namespace-same-path-carrier =
      sortedCell
        [
          { den.ful.ns.a1.c.k.nixos = uf "n1"; }
          { den.ful.ns.a1.c.k.nixos = uf "n2"; }
          (
            { den, ... }:
            {
              den.aspects.ns.a1.c = den.ful.ns.a1.c;
            }
          )
          { den.aspects.ns.a1.c.k.nixos = uf "l1"; }
          { den.aspects.ns.a1.c.k.nixos = uf "l2"; }
          (
            { den, ... }:
            {
              den.aspects.zz.ww = den.aspects.ns.a1.c;
            }
          )
          { den.aspects.zz.ww.k.nixos = uf "z1"; }
        ]
        (den: [
          den.aspects.zz.ww.k
          den.ful.ns.a1.c.k
          den.aspects.ns.a1.c.k
        ])
        (perUser [
          "l1"
          "l2"
          "n1"
          "n1"
          "n2"
          "n2"
          "z1"
        ]);
    # Every module key in a mixed fixture: shared only by one definition
    # reached through several positions. xx.yy.k emits one module per
    # definition, in the slots its definitions have among all of them, which
    # zz.ww.k's copies of e1 and e2 cannot know: those apply twice, as on
    # main, under keys of their own.
    test-module-keys-distinct = denTest (
      {
        den,
        igloo,
        config,
        ...
      }:
      {
        imports = [
          {
            den.hosts.x86_64-linux.igloo.users = {
              tux = { };
              pingu = { };
            };
          }
          base
          nestedAlias
          { den.aspects.xx.yy.k.nixos = uf "e1"; }
          { den.aspects.xx.yy.k.nixos = uf "e2"; }
          (
            { den, ... }:
            {
              den.aspects.zz.ww = den.aspects.xx.yy;
            }
          )
          { den.aspects.zz.ww.k = kp "k-zz"; }
          crossBar
          crossNested
        ];
        den.aspects.igloo.includes = [
          den.aspects.a1.c.k
          den.aspects.xx.yy.k
          den.aspects.zz.ww.k
          den.aspects.bar
          den.aspects.f1.f2
        ];
        expr = {
          kp = srt (ours igloo);
          shared = lib.filterAttrs (_: n: n > 1) (keyCounts config);
        };
        expected = {
          kp = srt (
            [
              "nac-bar-n"
              "nac-bar-os"
              "nac-k"
              "nac-k-zz"
            ]
            ++ perUser [
              "e1"
              "e1"
              "e2"
              "e2"
            ]
          );
          shared = {
            # a1.c.k's own, and carried by xx.yy.k and zz.ww.k
            "nixos@a1/c/k" = 3;
            # bar's own os, and carried into f1.f2's nixos
            "os@bar" = 2;
          };
        };
      }
    );

    # Under a parent fanned per user, a node carries the parent's ctx id
    # without being context-dependent, so its ctx part is stripped from its
    # keys: an index placed after it would go too, and every module of a
    # node with carried content would share one location.
    test-fanned-extended-alias =
      cell
        [
          base
          nestedAlias
          extK
          (fanned (den: [ den.aspects.xx.yy.k ]))
        ]
        par
        kps
        [
          "nac-k-extra"
          "nac-k"
        ];
    test-fanned-extended-alias-two-users =
      cell
        [
          base
          nestedAlias
          extK
          usersTwo
          (fanned (den: [ den.aspects.xx.yy.k ]))
        ]
        par
        kps
        [
          "nac-k-extra"
          "nac-k"
        ];
    test-fanned-two-carried =
      cell
        [
          base
          { den.aspects.bar.os.boot.kernelParams = [ "nac-bar-os" ]; }
          (
            { den, ... }:
            {
              den.aspects.f1.f2 = den.aspects.a1.c.k;
            }
          )
          (
            { den, ... }:
            {
              den.aspects.f1.f2.nixos = den.aspects.bar.os;
            }
          )
          (fanned (den: [ den.aspects.f1.f2 ]))
        ]
        par
        kps
        [
          "nac-bar-os"
          "nac-k"
        ];
    test-fanned-original-with-class-reference =
      cell
        [
          { den.aspects.b.k = kp "bk"; }
          { den.aspects.a1.c.k = kp "k"; }
          (
            { den, ... }:
            {
              den.aspects.a1.c.k.nixos = den.aspects.b.k.nixos;
            }
          )
          (fanned (den: [ den.aspects.a1.c.k ]))
        ]
        par
        kps
        [
          "nac-bk"
          "nac-k"
        ];
    test-fanned-host-user-parent =
      cell
        [
          base
          nestedAlias
          { den.aspects.xx.yy.k = kp "kx"; }
          (
            { den, ... }:
            {
              den.aspects.par =
                { host, user, ... }:
                {
                  includes = [ den.aspects.xx.yy.k ];
                };
            }
          )
        ]
        par
        kps
        [
          "nac-kx"
          "nac-k"
        ];
    # The same under a fan, where the carried group mixes a context-dependent
    # and a plain definition and the node has one of its own: main lost kx.
    test-fanned-mixed-carried-and-own =
      sortedCell
        [
          { den.aspects.a1.c.k.nixos = uf "o"; }
          { den.aspects.a1.c.k = kp "k"; }
          nestedAlias
          { den.aspects.xx.yy.k = kp "kx"; }
          (fanned (den: [ den.aspects.xx.yy.k ]))
        ]
        par
        (
          srt (
            [
              "nac-k"
              "nac-kx"
            ]
            ++ perUser [ "o" ]
          )
        );
    test-fanned-mixed-carried-and-own-both =
      sortedCell
        [
          { den.aspects.a1.c.k.nixos = uf "o"; }
          { den.aspects.a1.c.k = kp "k"; }
          nestedAlias
          { den.aspects.xx.yy.k = kp "kx"; }
          (fanned (den: [
            den.aspects.xx.yy.k
            den.aspects.a1.c.k
          ]))
          # Both paths inside the fanned parent: k and o still apply twice, as on
          # main (the fanned copies are keyed per instance); kx is kept.
        ]
        par
        (
          srt (
            [
              "nac-k"
              "nac-k"
              "nac-kx"
            ]
            ++ perUser [
              "o"
              "o"
            ]
          )
        );
    # A carried group mixing a namespace's and the local definitions at one
    # path takes a key no node takes.
    test-namespace-mixed-group =
      sortedCell [ nsMixed ]
        (den: [
          den.aspects.ns.a1.c.k
          den.aspects.xx.yy.k
        ])
        (srt [
          "nac-l1"
          "nac-l1"
          "nac-l2"
          "nac-l2"
          "nac-n1"
        ]);
    test-namespace-mixed-group-alias-first =
      sortedCell [ nsMixed ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.ns.a1.c.k
        ])
        (srt [
          "nac-l1"
          "nac-l1"
          "nac-l2"
          "nac-l2"
          "nac-n1"
        ]);
    test-namespace-mixed-group-local-alias-first =
      sortedCell [ nsMixedLocalFirst ]
        (den: [
          den.aspects.ns.a1.c.k
          den.aspects.xx.yy.k
        ])
        (srt [
          "nac-l1"
          "nac-l1"
          "nac-l2"
          "nac-l2"
          "nac-n1"
        ]);
    test-namespace-mixed-group-all-three =
      sortedCell [ nsMixed ]
        (den: [
          den.ful.ns.a1.c.k
          den.aspects.ns.a1.c.k
          den.aspects.xx.yy.k
        ])
        (srt [
          "nac-l1"
          "nac-l2"
          "nac-n1"
          "nac-n1"
        ]);
    # Local content at a path a namespace also has does not take the
    # namespace node's key.
    test-local-alias-beside-namespace-node =
      sortedCell [ nsLocal ]
        (den: [
          den.ful.ns.a1.c.k
          den.aspects.xx.yy.k
        ])
        [
          "nac-l1"
          "nac-n1"
        ];
    test-local-alias-beside-namespace-node-alias-first =
      sortedCell [ nsLocal ]
        (den: [
          den.aspects.xx.yy.k
          den.ful.ns.a1.c.k
        ])
        [
          "nac-l1"
          "nac-n1"
        ];
    test-local-alias-beside-namespace-and-local-nodes =
      sortedCell [ nsLocal ]
        (den: [
          den.ful.ns.a1.c.k
          den.aspects.ns.a1.c.k
          den.aspects.xx.yy.k
        ])
        [
          "nac-l1"
          "nac-n1"
        ];

    # Carried content takes the key its original node emits under, an
    # authored name included, never the key of another node that happens
    # to emit under the original's path.
    test-renamed-original-sibling-then-carrier =
      sortedCell [ renamed classRef ]
        (den: [
          den.aspects.a1.c.other
          den.aspects.xx.yy.k
        ])
        [
          "nac-other"
          "nac-source"
        ];
    test-renamed-original-carrier-then-sibling =
      sortedCell [ renamed classRef ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.a1.c.other
        ])
        [
          "nac-other"
          "nac-source"
        ];
    test-renamed-original-included-too =
      sortedCell [ renamed classRef ]
        (den: [
          den.aspects.a1.c.other
          den.aspects.xx.yy.k
          den.aspects.a1.c.k
        ])
        [
          "nac-other"
          "nac-source"
        ];
    test-renamed-original-and-carrier = sortedCell [ renamed classRef ] (den: [
      den.aspects.a1.c.k
      den.aspects.xx.yy.k
    ]) [ "nac-source" ];
    # A sibling authored the original's own key as its name, so both emit
    # under one key (as on main when both are included): carried content
    # then takes a key of its own and applies beside the original.
    test-sibling-named-as-original-then-carrier =
      sortedCell [ siblingNamedK classRef ]
        (den: [
          den.aspects.a1.c.other
          den.aspects.xx.yy.k
        ])
        [
          "nac-other"
          "nac-source"
        ];
    test-sibling-named-as-original-carrier-then-sibling =
      sortedCell [ siblingNamedK classRef ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.a1.c.other
        ])
        [
          "nac-other"
          "nac-source"
        ];
    # Settling a carried key reads only nodes the walk reached: an unselected
    # sibling is never evaluated, not even its name.
    test-unselected-sibling-not-evaluated = cell [
      {
        den.aspects.a1.c.k.nixos.boot.kernelParams = [ "nac-carried" ];
        den.aspects.a1.c.unused.name = abort "unselected sibling was evaluated";
      }
      classRef
    ] (den: [ den.aspects.xx.yy.k ]) kps [ "nac-carried" ];
    test-unselected-sibling-not-evaluated-with-original =
      cell
        [
          {
            den.aspects.a1.c.k.nixos.boot.kernelParams = [ "nac-carried" ];
            den.aspects.a1.c.unused.name = abort "unselected sibling was evaluated";
          }
          classRef
        ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.a1.c.k
        ])
        kps
        [ "nac-carried" ];
    # With the original and that sibling both included, the two collide by
    # themselves (as on main); the carried copy keeps its own key, so the
    # original's content still lands.
    test-sibling-named-as-original-all-three =
      sortedCell [ siblingNamedK classRef ]
        (den: [
          den.aspects.a1.c.other
          den.aspects.a1.c.k
          den.aspects.xx.yy.k
        ])
        [
          "nac-other"
          "nac-source"
        ];
    # The same across scopes: the sibling, reached in a user's scope, emits
    # under the original's key, so the carried copy keeps a key of its own
    # and the original's content applies twice, as on main. (The sibling's
    # own content is not delivered to the host here on main either.)
    test-sibling-named-as-original-across-scopes = denTest (
      { den, igloo, ... }:
      {
        imports = [
          {
            den.hosts.x86_64-linux.igloo.users.tux = { };
            den.schema.host.includes = [ den.batteries.mutual-provider ];
          }
          siblingNamedK
          classRef
        ];
        den.aspects.relay.provides.to-hosts.includes = [ den.aspects.a1.c.other ];
        den.aspects.tux.includes = [ den.aspects.relay ];
        den.aspects.igloo.includes = [
          den.aspects.a1.c.k
          den.aspects.xx.yy.k
        ];
        expr = srt (ours igloo);
        expected = [
          "nac-source"
          "nac-source"
        ];
      }
    );
    # Positions are told apart as lists: `a1."c/k"` is not `a1.c.k`.
    test-slash-named-sibling-then-carrier =
      sortedCell [ slashSibling ]
        (den: [
          den.aspects.a1."c/k"
          den.aspects.xx.yy.k
        ])
        [
          "nac-other"
          "nac-source"
        ];
    test-slash-named-sibling-carrier-first =
      sortedCell [ slashSibling ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.a1."c/k"
        ])
        [
          "nac-other"
          "nac-source"
        ];
    # The same for content carried from a namespace.
    test-slash-named-namespace-origins =
      sortedCell
        [
          {
            den.ful.ns.a1.c.k.nixos.boot.kernelParams = [ "nac-ns-k" ];
            den.ful.ns.a1."c/k".nixos.boot.kernelParams = [ "nac-ns-slash" ];
          }
          (
            { den, ... }:
            {
              den.aspects.xx.yy.k.nixos = den.ful.ns.a1.c.k.nixos;
            }
          )
          (
            { den, ... }:
            {
              den.aspects.pp.qq.k.nixos = den.ful.ns.a1."c/k".nixos;
            }
          )
        ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.pp.qq.k
        ])
        [
          "nac-ns-k"
          "nac-ns-slash"
        ];
    # A position's names are opaque in its key: a `/{` in one is not read
    # as the start of a ctx part.
    test-brace-named-origins =
      sortedCell [ braceOrigins ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.pp.qq.k
        ])
        [
          "nac-left"
          "nac-right"
        ];
    test-brace-named-origins-reversed =
      sortedCell [ braceOrigins ]
        (den: [
          den.aspects.pp.qq.k
          den.aspects.xx.yy.k
        ])
        [
          "nac-left"
          "nac-right"
        ];
    test-brace-named-namespace-origins =
      sortedCell
        [
          {
            den.ful.ns.a1."c/{left".nixos.boot.kernelParams = [ "nac-left" ];
            den.ful.ns.a1."c/{right".nixos.boot.kernelParams = [ "nac-right" ];
          }
          (
            { den, ... }:
            {
              den.aspects.xx.yy.k.nixos = den.ful.ns.a1."c/{left".nixos;
            }
          )
          (
            { den, ... }:
            {
              den.aspects.pp.qq.k.nixos = den.ful.ns.a1."c/{right".nixos;
            }
          )
        ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.pp.qq.k
        ])
        [
          "nac-left"
          "nac-right"
        ];
    # The same for a namespace's own name.
    test-brace-named-namespace =
      sortedCell [ braceNamespace ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.pp.qq.k
        ])
        [
          "nac-left"
          "nac-right"
        ];
    test-brace-named-namespace-reversed =
      sortedCell [ braceNamespace ]
        (den: [
          den.aspects.pp.qq.k
          den.aspects.xx.yy.k
        ])
        [
          "nac-left"
          "nac-right"
        ];
    # A carried module's location is its own form, never an index an
    # authored sibling name (`k[1]`) also makes.
    test-index-named-sibling-alias-first =
      sortedCell [ indexSibling ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.xx.yy."k[1]"
        ])
        [
          "nac-authored"
          "nac-extension"
          "nac-source"
        ];
    test-index-named-sibling-first =
      sortedCell [ indexSibling ]
        (den: [
          den.aspects.xx.yy."k[1]"
          den.aspects.xx.yy.k
        ])
        [
          "nac-authored"
          "nac-extension"
          "nac-source"
        ];
    test-index-renamed-sibling =
      sortedCell
        [
          { den.aspects.a1.c.k = kp "source"; }
          nestedAlias
          { den.aspects.xx.yy.k = kp "extension"; }
          {
            den.aspects.xx.yy.zz = kp "authored" // {
              name = "k[1]";
            };
          }
        ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.xx.yy.zz
        ])
        [
          "nac-authored"
          "nac-extension"
          "nac-source"
        ];
    test-index-named-siblings-two-groups =
      sortedCell
        [
          base
          { den.aspects.b1.d.k = kp "dk"; }
          (
            { den, ... }:
            {
              den.aspects.xx.yy = lib.mkMerge [
                den.aspects.a1.c
                den.aspects.b1.d
              ];
            }
          )
          { den.aspects.xx.yy.k = kp "extension"; }
          { den.aspects.xx.yy."k[1]" = kp "k1"; }
          { den.aspects.xx.yy."k[2]" = kp "k2"; }
        ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.xx.yy."k[1]"
          den.aspects.xx.yy."k[2]"
        ])
        [
          "nac-dk"
          "nac-extension"
          "nac-k"
          "nac-k1"
          "nac-k2"
        ];
    test-index-named-sibling-fanned =
      sortedCell
        [
          indexSibling
          (fanned (den: [
            den.aspects.xx.yy.k
            den.aspects.xx.yy."k[1]"
          ]))
        ]
        par
        [
          "nac-authored"
          "nac-extension"
          "nac-source"
        ];
    # The node's own module keeps the slot it has without carried content,
    # here `[1]` after the carried per-user module: an authored sibling `k[0]`
    # does not take it.
    test-native-slot-alias-first =
      sortedCell [ nativeSlot ]
        (den: [
          den.aspects.xx.yy.k
          den.aspects.xx.yy."k[0]"
        ])
        [
          "nac-authored"
          "nac-extension"
          "nac-source-pingu"
          "nac-source-tux"
        ];
    test-native-slot-authored-first =
      sortedCell [ nativeSlot ]
        (den: [
          den.aspects.xx.yy."k[0]"
          den.aspects.xx.yy.k
        ])
        [
          "nac-authored"
          "nac-extension"
          "nac-source-pingu"
          "nac-source-tux"
        ];
    # A carried class value evaluated with pipe values targeted at its
    # original only is a different evaluation from the original's: both apply.
    test-targeted-pipe-original-first =
      sortedCell [ targetedPipe ]
        (den: [
          den.aspects.producer
          den.aspects.special
          den.aspects.xx.yy
        ])
        [
          "nac-a"
          "nac-b"
          "nac-c"
          "nac-special-only"
        ];
    test-targeted-pipe-alias-first =
      sortedCell [ targetedPipe ]
        (den: [
          den.aspects.producer
          den.aspects.xx.yy
          den.aspects.special
        ])
        [
          "nac-a"
          "nac-b"
          "nac-c"
          "nac-special-only"
        ];
    # Across scopes a carried copy keeps a key of its own: pipe targeting is
    # scope-local, so here the host's targeted values reach only `special`,
    # and the copy tux delivers keeps tux's.
    test-cross-scope-targeted-original = denTest (
      { den, igloo, ... }:
      {
        imports = [ crossScope ];
        den.quirks.items.description = "Items";
        den.aspects.producer.items = [
          "a"
          "b"
        ];
        den.aspects.tux.items = [
          "a"
          "b"
          "c"
        ];
        den.aspects.special.nixos =
          { items, ... }:
          {
            boot.kernelParams = map (item: "nac-${item}") items;
          };
        den.aspects.igloo.includes = [ den.aspects.producer ];
        den.policies.o814-host-pipes =
          { host, ... }@ctx:
          let
            inherit (den.lib.policy) pipe;
          in
          lib.optionals ((ctx.__entityKind or null) == "host") [
            (pipe.from "items" [
              (pipe.filter (_: false))
              (pipe.append "special-only")
              (pipe.to [ den.aspects.special ])
            ])
          ];
        den.default.includes = [ den.policies.o814-host-pipes ];
        expr = srt (ours igloo);
        expected = [
          "nac-a"
          "nac-b"
          "nac-c"
          "nac-special-only"
        ];
      }
    );
    # The same without pipes: the copy applies beside the original, as main.
    test-cross-scope-control = denTest (
      { den, igloo, ... }:
      {
        imports = [ crossScope ];
        den.aspects.special = kp "special";
        expr = srt (ours igloo);
        expected = [
          "nac-special"
          "nac-special"
        ];
      }
    );
    # A node whose modules are all carried still lands as itself.
    test-late-hasaspect-all-carried =
      cell
        [
          base
          { den.aspects.b1.d.k = kp "dk"; }
          (
            { den, ... }:
            {
              den.aspects.xx.yy = lib.mkMerge [
                den.aspects.a1.c
                den.aspects.b1.d
              ];
            }
          )
          lateReader
        ]
        (den: [
          den.aspects.reader
          den.aspects.xx.yy.k
        ])
        lateRead
        {
          kp = [
            "nac-dk"
            "nac-k"
          ];
          orig = "f";
          alias = "T";
        };
    test-module-keys-distinct-renamed = denTest (
      {
        den,
        igloo,
        config,
        ...
      }:
      {
        imports = [
          { den.hosts.x86_64-linux.igloo.users.tux = { }; }
          renamed
          classRef
        ];
        den.aspects.igloo.includes = [
          den.aspects.a1.c.other
          den.aspects.xx.yy.k
          den.aspects.a1.c.k
        ];
        expr = {
          kp = srt (ours igloo);
          shared = lib.filterAttrs (_: n: n > 1) (keyCounts config);
          own = builtins.attrNames (lib.filterAttrs (k: _: lib.hasPrefix "nixos@a1/c/" k) (keyCounts config));
        };
        expected = {
          kp = [
            "nac-other"
            "nac-source"
          ];
          # the renamed original's own key, and its content carried into xx.yy.k
          shared."nixos@a1/c/renamed" = 2;
          own = [
            "nixos@a1/c/k"
            "nixos@a1/c/renamed"
          ];
        };
      }
    );

    # List-valued class keys: list definitions of a nested key concatenate
    # into one bare list, so the definitions are read from the node; the
    # inherited modules apply once, the alias's own are kept, in the same
    # order as for attrset content.
    test-list-extended-orig-first = cell listExtended ab kps [
      "nac-y"
      "nac-x"
      "nac-b"
      "nac-a"
    ];
    test-list-extended-alias-first = cell listExtended ba kps [
      "nac-b"
      "nac-a"
      "nac-y"
      "nac-x"
    ];
    test-list-extended-alias-only = cell listExtended (den: [ den.aspects.xx.yy.k ]) kps [
      "nac-y"
      "nac-x"
      "nac-b"
      "nac-a"
    ];
    test-list-extended-independent-control =
      cell
        [
          {
            den.aspects.a1.c.k.nixos = [
              (listMod "a")
              (listMod "b")
            ];
          }
          {
            den.aspects.solo.nixos = [
              (listMod "x")
              (listMod "y")
            ];
          }
        ]
        (den: [
          den.aspects.a1.c.k
          den.aspects.solo
        ])
        kps
        [
          "nac-y"
          "nac-x"
          "nac-b"
          "nac-a"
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
