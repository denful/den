# Two `den._.forward`s in one scope sharing fromClass / intoClass / intoPath
# but naming different source aspects via `fromAspect` must both deliver; the
# same forward reached twice must still deliver once.
{ denTest, ... }:
let
  targetModule =
    { lib, ... }:
    {
      options.forwardTarget = lib.mkOption {
        type = lib.types.submodule {
          options.items = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
          };
        };
        default = { };
      };
    };

  cell =
    {
      guarded,
      classB ? "src",
      sourceB ? "b",
      expected ? [
        "a"
        "b"
      ],
    }:
    denTest (
      {
        den,
        lib,
        igloo,
        ...
      }:
      let
        fwd =
          cls: src:
          { class, aspect-chain }:
          den._.forward (
            {
              each = lib.singleton null;
              fromClass = _: cls;
              intoClass = _: "nixos";
              intoPath = _: [ "forwardTarget" ];
              fromAspect = _: den.aspects.${src};
            }
            // lib.optionalAttrs guarded { guard = _: true; }
          );
      in
      {
        den.hosts.x86_64-linux.igloo = { };

        den.aspects.a.src.items = [ "a" ];
        den.aspects.b.${classB}.items = [ "b" ];

        den.aspects.igloo = {
          nixos.imports = [ targetModule ];
          includes = [
            (fwd "src" "a")
            (fwd classB sourceB)
          ];
        };

        expr = lib.sort lib.lessThan igloo.forwardTarget.items;
        inherit expected;
      }
    );

  hmCell =
    { guarded, order }:
    denTest (
      {
        den,
        lib,
        igloo,
        ...
      }:
      let
        fwd =
          cls: src:
          den._.forward (
            {
              each = lib.singleton null;
              fromClass = _: cls;
              intoClass = _: "homeManager";
              intoPath = _: [
                "home"
                "file"
                "x"
              ];
              fromAspect = _: den.aspects.${src};
            }
            // lib.optionalAttrs guarded { guard = { options, ... }: options ? home; }
          );
        forwards = {
          H = fwd "srci" "igloo";
          P = fwd "srcu" "pingu";
          A = fwd "srcu" "aaron";
        };
      in
      {
        den.hosts.x86_64-linux.igloo.users = {
          tux = { };
          pingu = { };
          aaron = { };
        };
        den.default.includes = map (n: forwards.${n}) order;

        den.aspects.igloo.srci.text = "H";
        den.aspects.pingu.srcu.text = "P";
        den.aspects.aaron.srcu.text = "A";
        den.aspects.igloo.nixos.home-manager.users.tux.home.file."x".text = "R";

        expr = lib.sort lib.lessThan (
          lib.filter (l: l != "") (lib.splitString "\n" igloo.home-manager.users.tux.home.file."x".text)
        );
        expected = [
          "A"
          "H"
          "P"
          "R"
        ];
      }
    );
in
{
  flake.tests.deadbugs.forward-same-class-distinct-sources = {
    test-unguarded = cell { guarded = false; };
    test-guarded = cell { guarded = true; };
    test-control-unguarded-distinct-class = cell {
      guarded = false;
      classB = "srcB";
    };
    test-control-guarded-distinct-class = cell {
      guarded = true;
      classB = "srcB";
    };
    test-same-forward-twice-unguarded = cell {
      guarded = false;
      sourceB = "a";
      expected = [ "a" ];
    };
    test-same-forward-twice-guarded = cell {
      guarded = true;
      sourceB = "a";
      expected = [ "a" ];
    };
    test-home-manager-guarded-hpa = hmCell {
      guarded = true;
      order = [
        "H"
        "P"
        "A"
      ];
    };
    test-home-manager-guarded-aph = hmCell {
      guarded = true;
      order = [
        "A"
        "P"
        "H"
      ];
    };
    test-home-manager-unguarded-hpa = hmCell {
      guarded = false;
      order = [
        "H"
        "P"
        "A"
      ];
    };
    test-home-manager-unguarded-aph = hmCell {
      guarded = false;
      order = [
        "A"
        "P"
        "H"
      ];
    };
  };
}
