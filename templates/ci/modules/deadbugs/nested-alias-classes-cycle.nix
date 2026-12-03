# Aliasing a nested aspect into a root aspect (`den.aspects.zz =
# den.aspects.a1.a2.c`) recursed from depth 2 on: den.classes reads every root
# aspect, zz included, and building a nested value asked den.classes whether
# each key was a class. Nested values are now shaped structurally at every
# depth, as depth 1 always was, and class-vs-child stays a pipeline decision.
{ denTest, lib, ... }:
let
  depths = [
    1
    2
    3
    6
    8
  ];

  # a1 … an
  X = n: map (i: "a${toString i}") (lib.range 1 n);

  at =
    p: v:
    lib.setAttrByPath (
      [
        "den"
        "aspects"
      ]
      ++ p
    ) v;

  # A missing path fails loudly instead of reading as an empty aspect.
  get =
    den: p:
    assert lib.assertMsg (lib.hasAttrByPath p den.aspects) "missing den.aspects.${lib.showOption p}";
    lib.getAttrFromPath p den.aspects;

  kp = tag: { nixos.boot.kernelParams = [ "nac-${tag}" ]; };

  ours = igloo: builtins.filter (lib.hasPrefix "nac-") igloo.boot.kernelParams;

  aliasZz =
    p:
    { den, ... }:
    {
      den.aspects.zz = get den p;
    };

  # One cell per depth, named test-<name>-d<n>.
  perDepth =
    name: ds: mk:
    lib.listToAttrs (
      map (n: {
        name = "test-${name}-d${toString n}";
        value = denTest (mk n);
      }) ds
    );
in
{
  flake.tests.nested-alias-classes-cycle =

    # Own child: zz = a1.….an.c
    perDepth "alias-child" depths (
      n:
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        imports = [
          (at (X n ++ [ "c" ]) (kp "child"))
          (aliasZz (X n ++ [ "c" ]))
        ];
        den.aspects.igloo.includes = [ den.aspects.zz ];
        expr = ours igloo;
        expected = [ "nac-child" ];
      }
    )

    # Provides child: zz = a1.….an.provides.p
    // perDepth "alias-provides" depths (
      n:
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        imports = [
          (at (
            X n
            ++ [
              "provides"
              "p"
            ]
          ) (kp "provided"))
          (aliasZz (
            X n
            ++ [
              "provides"
              "p"
            ]
          ))
        ];
        den.aspects.igloo.includes = [ den.aspects.zz ];
        expr = ours igloo;
        expected = [ "nac-provided" ];
      }
    )

    # The aliased child is defined by two files; both definitions arrive.
    // perDepth "alias-child-two-files" [ 2 3 6 ] (
      n:
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        imports = [
          (at (X n ++ [ "c" ]) (kp "two-a"))
          (at (X n ++ [ "c" ]) {
            nixos.environment.variables.NAC_TWO = "b";
          })
          (aliasZz (X n ++ [ "c" ]))
        ];
        den.aspects.igloo.includes = [ den.aspects.zz ];
        expr = {
          kp = ours igloo;
          env = igloo.environment.variables.NAC_TWO or "absent";
        };
        expected = {
          kp = [ "nac-two-a" ];
          env = "b";
        };
      }
    )

    # The alias target declares a class; den.classes sees it through the alias.
    // perDepth "alias-target-declares-class" [ 2 6 ] (
      n:
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        imports = [
          (at (X n ++ [ "c" ]) (kp "declares" // { classes.nacz.description = "declared by the target"; }))
          (aliasZz (X n ++ [ "c" ]))
        ];
        den.aspects.igloo.includes = [ den.aspects.zz ];
        expr = {
          kp = ours igloo;
          cls = den.classes.nacz.description or "absent";
        };
        expected = {
          kp = [ "nac-declares" ];
          cls = "declared by the target";
        };
      }
    )

    # Class content below depth 1 is emitted as module content, without the
    # navigation keys (`_`, `__aspectChain`) that NixOS would reject.
    // perDepth "nested-class-content-emits" [ 2 6 ] (
      n:
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        imports = [ (at (X n) (kp "emit")) ];
        den.aspects.igloo.includes = [ (get den (X n)) ];
        expr = ours igloo;
        expected = [ "nac-emit" ];
      }
    )

    # A key named after a user-declared class stays class content: the
    # sibling-wide include `._` does not pick it up as a child aspect.
    // perDepth "declared-class-key-is-not-a-child" [ 2 6 ] (
      n:
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        imports = [
          { den.aspects.gui.classes.nacw.description = "user class"; }
          (at (X n ++ [ "nacw" ]) (kp "w-as-child"))
          (at (X n ++ [ "sib" ]) (kp "sibling"))
        ];
        den.aspects.igloo.includes = [ (get den (X n))._ ];
        expr = ours igloo;
        expected = [ "nac-sibling" ];
      }
    )

    # Control for the cell above: undeclared, the same key is a child aspect.
    // perDepth "undeclared-key-is-a-child" [ 2 6 ] (
      n:
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        imports = [
          (at (X n ++ [ "nacw" ]) (kp "w-as-child"))
          (at (X n ++ [ "sib" ]) (kp "sibling"))
        ];
        den.aspects.igloo.includes = [ (get den (X n))._ ];
        expr = builtins.sort (a: b: a < b) (ours igloo);
        expected = [
          "nac-sibling"
          "nac-w-as-child"
        ];
      }
    )

    # Shaping a nested value forces nothing it does not return: poisoned
    # siblings of the alias target, child-shaped and class-named, stay unread.
    // perDepth "alias-leaves-siblings-unforced" [ 2 6 ] (
      n:
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        imports = [
          (at (X n ++ [ "c" ]) (kp "lazy"))
          (at (X n ++ [ "poison" ]) (throw "nac: unrelated child sibling forced"))
          (at (X n ++ [ "nixos" ]) (throw "nac: unrelated class sibling forced"))
          (aliasZz (X n ++ [ "c" ]))
        ];
        den.aspects.igloo.includes = [ den.aspects.zz ];
        expr = ours igloo;
        expected = [ "nac-lazy" ];
      }
    )

    # Tracked in #814: a child reached through a nested-key alias takes the alias's identity, so both paths emit it, as depth 1 does.
    // perDepth "nested-key-alias-child-emitted-per-path" [ 1 2 3 6 ] (
      n:
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        imports = [
          (at (
            X n
            ++ [
              "c"
              "k"
            ]
          ) (kp "k"))
          (
            { den, ... }:
            {
              den.aspects.xx.yy = get den (X n ++ [ "c" ]);
            }
          )
        ];
        den.aspects.igloo.includes = [
          (get den (
            X n
            ++ [
              "c"
              "k"
            ]
          ))
          den.aspects.xx.yy.k
        ];
        expr = {
          kp = ours igloo;
          chain = den.aspects.xx.yy.k.__aspectChain;
        };
        expected = {
          kp = [
            "nac-k"
            "nac-k"
          ];
          chain = [
            "xx"
            "yy"
            "k"
          ];
        };
      }
    )

    # A sub-attrset of class content carries the navigation keys at every depth, as root depth (d0) already did.
    // perDepth "reused-class-sub-attrset-carries-navigation" [ 0 1 2 3 6 ] (
      n:
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        imports = [
          (at (X n ++ [ "c" ]) { nixos.environment.etc.nac-reuse.text = "r"; })
          (
            { den, ... }:
            {
              den.aspects.igloo.nixos.environment = (get den (X n ++ [ "c" ])).nixos.environment;
            }
          )
        ];
        expr = igloo.environment.etc.nac-reuse.text;
        expectedError = {
          type = "ThrownError";
          msg = "The option `environment._' does not exist";
        };
      }
    );
}
