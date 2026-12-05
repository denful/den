# Two `den._.forward`s in one scope sharing fromClass / intoClass / intoPath
# but naming different source aspects via `fromAspect` must both deliver; the
# same forward reached twice must still deliver once. A source with no name
# (an inline attrset or a bare function) is told apart by where its forward
# is declared, so two such declarations both deliver while one declaration
# reached through two include paths delivers once.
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
    {
      guarded,
      order,
      expected ? [
        "A"
        "H"
        "P"
        "R"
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
              fromAspect = _: src;
            }
            // lib.optionalAttrs guarded { guard = { options, ... }: options ? home; }
          );
        forwards = {
          H = fwd "srci" den.aspects.igloo;
          P = fwd "srcu" den.aspects.pingu;
          A = fwd "srcu" den.aspects.aaron;
          Q = fwd "srcq" { srcq.text = "Q"; };
          F = fwd "srcq" (
            { host, ... }:
            {
              srcq.text = "F";
            }
          );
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
        inherit expected;
      }
    );

  # `srcs` pick each forward's `fromAspect`: a named aspect, an inline
  # attrset, or a bare function. `layout` places the forwards: side by side
  # in one includes list, or one declaration in `shared` reached twice (the
  # aspect dedup collapses `shared` there; the home-manager anon cells are
  # the ones a route dedup failure turns red).
  anonCell =
    {
      guarded,
      srcs,
      layout ? "siblings",
      wrapped ? false,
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
        sources = {
          named-a = den.aspects.a;
          named-b = den.aspects.b;
          attrs-a.src.items = [ "a" ];
          attrs-b.src.items = [ "b" ];
          fn-a =
            { host, ... }:
            {
              src.items = [ "a" ];
            };
          fn-b =
            { host, ... }:
            {
              src.items = [ "b" ];
            };
        };
        fwd0 =
          src:
          den._.forward (
            {
              each = lib.singleton null;
              fromClass = _: "src";
              intoClass = _: "nixos";
              intoPath = _: [ "forwardTarget" ];
              fromAspect = _: sources.${src};
            }
            // lib.optionalAttrs guarded { guard = _: true; }
          );
        fwd = src: if wrapped then { class, aspect-chain }: fwd0 src else fwd0 src;
        forwards = map fwd srcs;
      in
      {
        den.hosts.x86_64-linux.igloo = { };

        den.aspects.a.src.items = [ "a" ];
        den.aspects.b.src.items = [ "b" ];
        den.aspects.shared.includes = forwards;
        den.aspects.via.includes = [ den.aspects.shared ];

        den.aspects.igloo = {
          nixos.imports = [ targetModule ];
          includes =
            if layout == "siblings" then
              forwards
            else
              [
                den.aspects.shared
                den.aspects.via
              ];
        };

        expr = lib.sort lib.lessThan igloo.forwardTarget.items;
        inherit expected;
      }
    );
  # One declaration under a `{ host, user }:` wrapper in `den.default`: its
  # host-scope fan-out copies must key as the copy at each user's own scope,
  # which shadows them, so each user delivers once.
  fannedCell =
    { kind, expected }:
    denTest (
      {
        den,
        lib,
        igloo,
        ...
      }:
      let
        src =
          user:
          {
            named = den.aspects.a;
            attrs.src.items = [ "a" ];
            fn-static =
              { host, ... }:
              {
                src.items = [ "a" ];
              };
            fn-user =
              { host, ... }:
              {
                src.items = [ user.name ];
              };
          }
          .${kind};
      in
      {
        den.hosts.x86_64-linux.igloo.users = {
          tux = { };
          pingu = { };
        };
        den.aspects.a.src.items = [ "a" ];
        den.aspects.igloo.nixos.imports = [ targetModule ];
        den.default.includes = [
          (
            { host, user }:
            den._.forward {
              each = lib.singleton null;
              fromClass = _: "src";
              intoClass = _: "nixos";
              intoPath = _: [ "forwardTarget" ];
              fromAspect = _: src user;
              receiver = host;
            }
          )
        ];
        expr = lib.sort lib.lessThan igloo.forwardTarget.items;
        inherit expected;
      }
    );

  # Two declarations sharing one let-bound anonymous source. Anonymous
  # forwards are keyed by declaration, so both deliver; a named source
  # declared twice still delivers once (test-same-forward-twice-*).
  sharedValueCell =
    { guarded }:
    denTest (
      {
        den,
        lib,
        igloo,
        ...
      }:
      let
        source.src.items = [ "a" ];
        fwd = den._.forward (
          {
            each = lib.singleton null;
            fromClass = _: "src";
            intoClass = _: "nixos";
            intoPath = _: [ "forwardTarget" ];
            fromAspect = _: source;
          }
          // lib.optionalAttrs guarded { guard = _: true; }
        );
      in
      {
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo = {
          nixos.imports = [ targetModule ];
          includes = [
            fwd
            fwd
          ];
        };
        expr = lib.sort lib.lessThan igloo.forwardTarget.items;
        expected = [
          "a"
          "a"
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
    test-anon-attrs-unguarded = anonCell {
      guarded = false;
      srcs = [
        "attrs-a"
        "attrs-b"
      ];
    };
    test-anon-attrs-guarded = anonCell {
      guarded = true;
      srcs = [
        "attrs-a"
        "attrs-b"
      ];
    };
    test-anon-fn-unguarded = anonCell {
      guarded = false;
      srcs = [
        "fn-a"
        "fn-b"
      ];
    };
    test-anon-fn-guarded = anonCell {
      guarded = true;
      srcs = [
        "fn-a"
        "fn-b"
      ];
    };
    test-anon-attrs-wrapped-guarded = anonCell {
      guarded = true;
      wrapped = true;
      srcs = [
        "attrs-a"
        "attrs-b"
      ];
    };
    test-mixed-named-anon-unguarded = anonCell {
      guarded = false;
      srcs = [
        "named-a"
        "attrs-b"
      ];
    };
    test-mixed-named-anon-guarded = anonCell {
      guarded = true;
      srcs = [
        "named-a"
        "fn-b"
      ];
    };
    test-anon-two-paths-unguarded = anonCell {
      guarded = false;
      layout = "two-paths";
      srcs = [ "attrs-a" ];
      expected = [ "a" ];
    };
    test-anon-two-paths-guarded = anonCell {
      guarded = true;
      layout = "two-paths";
      srcs = [ "attrs-a" ];
      expected = [ "a" ];
    };
    test-home-manager-anon-guarded = hmCell {
      guarded = true;
      order = [
        "H"
        "Q"
        "F"
      ];
      expected = [
        "F"
        "H"
        "Q"
        "R"
      ];
    };
    test-home-manager-anon-unguarded = hmCell {
      guarded = false;
      order = [
        "H"
        "Q"
        "F"
      ];
      expected = [
        "F"
        "H"
        "Q"
        "R"
      ];
    };
    test-fanned-named = fannedCell {
      kind = "named";
      expected = [ "a" ];
    };
    test-fanned-anon-attrs = fannedCell {
      kind = "attrs";
      expected = [
        "a"
        "a"
      ];
    };
    test-fanned-anon-fn-static = fannedCell {
      kind = "fn-static";
      expected = [
        "a"
        "a"
      ];
    };
    test-fanned-anon-fn-per-user = fannedCell {
      kind = "fn-user";
      expected = [
        "pingu"
        "tux"
      ];
    };
    test-shared-anon-value-unguarded = sharedValueCell { guarded = false; };
    test-shared-anon-value-guarded = sharedValueCell { guarded = true; };
  };
}
