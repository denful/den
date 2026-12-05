# A class key may hold a list of modules (`den.aspects.x.nixos = [ m1 m2 ];`),
# the way one aspect is defined across several files. Through the
# `den.aspects` option type a list definition reached the class as one module
# that was itself a list ("Module imports can't be nested lists"), and a nested
# list aspect included under a fanned parent kept only its first module. Every
# element must arrive once, in authored order, beside the key's other
# definitions, on every path. A list inside the list stays an error.
{ denTest, lib, ... }:
let
  m = t: { boot.kernelParams = [ "lk-${t}" ]; };
  mfn =
    t:
    { config, ... }:
    {
      boot.kernelParams = [ "lk-${t}" ];
    };
  h = t: { home.sessionVariables."LK_${t}" = t; };

  ours = igloo: builtins.filter (lib.hasPrefix "lk-") igloo.boot.kernelParams;
  oursHm = hm: lib.filterAttrs (n: _: lib.hasPrefix "LK" n) hm.home.sessionVariables;

  users = {
    tux = { };
    pingu = { };
  };

  cell =
    body:
    denTest (
      { igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users = users;
        imports = [ body ];
        expr = ours igloo;
      }
    );

  hmCell =
    body:
    denTest (
      { tuxHm, pinguHm, ... }:
      {
        den.hosts.x86_64-linux.igloo.users = users;
        imports = [ body ];
        expr = {
          tux = oursHm tuxHm;
          pingu = oursHm pinguHm;
        };
      }
    );

  # A parent fanned per user, including `inc`.
  fanned =
    inc:
    { user, ... }:
    {
      includes = [ inc ];
    };
in
{
  flake.tests.list-class-key = {

    # Control: the same content as one attrset module.
    test-control-attrset = cell (
      { den, ... }:
      {
        den.aspects.x.nixos.boot.kernelParams = [
          "lk-a"
          "lk-b"
        ];
        den.aspects.igloo.includes = [ den.aspects.x ];
        expected = [
          "lk-a"
          "lk-b"
        ];
      }
    );

    # The module system lists definitions in reverse module order, so a list
    # class key reads back exactly as `imports = [ … ]` of the same modules:
    # last element first. Every expectation below is in that order.
    test-control-imports = cell (
      { den, ... }:
      {
        den.aspects.x.nixos.imports = [
          (m "a")
          (m "b")
        ];
        den.aspects.igloo.includes = [ den.aspects.x ];
        expected = [
          "lk-b"
          "lk-a"
        ];
      }
    );

    test-declared = cell (
      { den, ... }:
      {
        den.aspects.x.nixos = [
          (m "a")
          (m "b")
        ];
        den.aspects.igloo.includes = [ den.aspects.x ];
        expected = [
          "lk-b"
          "lk-a"
        ];
      }
    );

    test-single-element = cell (
      { den, ... }:
      {
        den.aspects.x.nixos = [ (m "a") ];
        den.aspects.igloo.includes = [ den.aspects.x ];
        expected = [ "lk-a" ];
      }
    );

    test-empty-list = cell (
      { den, ... }:
      {
        den.aspects.x.nixos = [ ];
        den.aspects.igloo.includes = [ den.aspects.x ];
        expected = [ ];
      }
    );

    test-function-and-path-elements = cell (
      { den, ... }:
      {
        den.aspects.x.nixos = [
          (m "a")
          (mfn "b")
          ../../fixtures/list-class-key-module.nix
        ];
        den.aspects.igloo.includes = [ den.aspects.x ];
        expected = [
          "lk-path"
          "lk-b"
          "lk-a"
        ];
      }
    );

    test-host-own-aspect = cell (_: {
      den.aspects.igloo.nixos = [
        (m "a")
        (m "b")
      ];
      expected = [
        "lk-b"
        "lk-a"
      ];
    });

    test-inline-include = cell (_: {
      den.aspects.igloo.includes = [
        {
          nixos = [
            (m "a")
            (m "b")
          ];
        }
      ];
      expected = [
        "lk-b"
        "lk-a"
      ];
    });

    test-nested = cell (
      { den, ... }:
      {
        den.aspects.a1.lk.nixos = [
          (m "a")
          (m "b")
        ];
        den.aspects.igloo.includes = [ den.aspects.a1.lk ];
        expected = [
          "lk-b"
          "lk-a"
        ];
      }
    );

    test-provides = cell (
      { den, ... }:
      {
        den.aspects.a1.provides.lk.nixos = [
          (m "a")
          (m "b")
        ];
        den.aspects.igloo.includes = [ den.aspects.a1._.lk ];
        expected = [
          "lk-b"
          "lk-a"
        ];
      }
    );

    # Worked before: the list never passes through the option type.
    test-parametric-body = cell (
      { den, ... }:
      {
        den.aspects.x =
          { host, ... }:
          {
            nixos = [
              (m "a-${host.name}")
              (m "b-${host.name}")
            ];
          };
        den.aspects.igloo.includes = [ den.aspects.x ];
        expected = [
          "lk-b-igloo"
          "lk-a-igloo"
        ];
      }
    );

    # The intended use: one aspect's class key written in several files.
    test-multi-file-list-and-attrset = cell (
      { den, ... }:
      {
        imports = [
          {
            den.aspects.x.nixos = [
              (m "a")
              (m "b")
            ];
          }
          { den.aspects.x.nixos = m "c"; }
        ];
        den.aspects.igloo.includes = [ den.aspects.x ];
        expected = [
          "lk-c"
          "lk-b"
          "lk-a"
        ];
      }
    );

    test-multi-file-attrset-then-list = cell (
      { den, ... }:
      {
        imports = [
          { den.aspects.x.nixos = m "a"; }
          {
            den.aspects.x.nixos = [
              (m "b")
              (m "c")
            ];
          }
        ];
        den.aspects.igloo.includes = [ den.aspects.x ];
        expected = [
          "lk-c"
          "lk-b"
          "lk-a"
        ];
      }
    );

    test-multi-file-two-lists = cell (
      { den, ... }:
      {
        imports = [
          {
            den.aspects.x.nixos = [
              (m "a")
              (m "b")
            ];
          }
          {
            den.aspects.x.nixos = [
              (m "c")
              (mfn "d")
            ];
          }
        ];
        den.aspects.igloo.includes = [ den.aspects.x ];
        expected = [
          "lk-d"
          "lk-c"
          "lk-b"
          "lk-a"
        ];
      }
    );

    # Fanned per user: the content names no user, so both users' copies are
    # one module each.
    test-fan-declared = cell (
      { den, ... }:
      {
        den.aspects.x.nixos = [
          (m "a")
          (m "b")
        ];
        den.aspects.par = fanned den.aspects.x;
        den.aspects.igloo.includes = [ den.aspects.par ];
        expected = [
          "lk-b"
          "lk-a"
        ];
      }
    );

    test-fan-body = cell (
      { den, ... }:
      {
        den.aspects.par =
          { user, ... }:
          {
            nixos = [
              (m "a-${user.name}")
              (m "b-${user.name}")
            ];
          };
        den.aspects.igloo.includes = [ den.aspects.par ];
        expected = [
          "lk-b-tux"
          "lk-a-tux"
          "lk-b-pingu"
          "lk-a-pingu"
        ];
      }
    );

    # Control for the next two: one module on the same shape.
    test-fan-nested-control = cell (
      { den, ... }:
      {
        den.aspects.a1.lk.nixos.boot.kernelParams = [
          "lk-a"
          "lk-b"
        ];
        den.aspects.par = fanned den.aspects.a1.lk;
        den.aspects.igloo.includes = [ den.aspects.par ];
        expected = [
          "lk-a"
          "lk-b"
        ];
      }
    );

    # Kept only the first element, with no error.
    test-fan-nested = cell (
      { den, ... }:
      {
        den.aspects.a1.lk.nixos = [
          (m "a")
          (m "b")
        ];
        den.aspects.par = fanned den.aspects.a1.lk;
        den.aspects.igloo.includes = [ den.aspects.par ];
        expected = [
          "lk-b"
          "lk-a"
        ];
      }
    );

    test-fan-nested-three = cell (
      { den, ... }:
      {
        den.aspects.a1.lk.nixos = [
          (m "a")
          (m "b")
          (m "c")
        ];
        den.aspects.par = fanned den.aspects.a1.lk;
        den.aspects.igloo.includes = [ den.aspects.par ];
        expected = [
          "lk-c"
          "lk-b"
          "lk-a"
        ];
      }
    );

    test-fan-nested-multi-file = cell (
      { den, ... }:
      {
        imports = [
          {
            den.aspects.a1.lk.nixos = [
              (m "a")
              (m "b")
            ];
          }
          { den.aspects.a1.lk.nixos = m "c"; }
        ];
        den.aspects.par = fanned den.aspects.a1.lk;
        den.aspects.igloo.includes = [ den.aspects.par ];
        expected = [
          "lk-c"
          "lk-b"
          "lk-a"
        ];
      }
    );

    # A definition naming the fanned user emits on its own, so the key's
    # other definitions do too, each under its own index.
    test-fan-multi-def-names-user = cell (
      { den, ... }:
      {
        imports = [
          {
            den.aspects.x.nixos = [
              (m "a")
              (m "b")
            ];
          }
          {
            den.aspects.x.nixos =
              { user, ... }:
              {
                boot.kernelParams = [ "lk-u-${user.name}" ];
              };
          }
        ];
        den.aspects.par = fanned den.aspects.x;
        den.aspects.igloo.includes = [ den.aspects.par ];
        expected = [
          "lk-u-tux"
          "lk-u-pingu"
          "lk-b"
          "lk-a"
        ];
      }
    );

    # The same with attrset definitions only: the index placement, not the
    # list, decides whether the second definition survives.
    test-fan-multi-def-names-user-attrsets = cell (
      { den, ... }:
      {
        imports = [
          { den.aspects.x.nixos = m "a"; }
          { den.aspects.x.nixos = m "b"; }
          {
            den.aspects.x.nixos =
              { user, ... }:
              {
                boot.kernelParams = [ "lk-u-${user.name}" ];
              };
          }
        ];
        den.aspects.par = fanned den.aspects.x;
        den.aspects.igloo.includes = [ den.aspects.par ];
        expected = [
          "lk-u-tux"
          "lk-u-pingu"
          "lk-b"
          "lk-a"
        ];
      }
    );

    # A list inside the list is the module system's error, as before.
    test-nested-list-errors = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users = users;
        den.aspects.x.nixos = [
          [ (m "a") ]
          (m "b")
        ];
        den.aspects.igloo.includes = [ den.aspects.x ];
        expr = ours igloo;
        expectedError = {
          type = "ThrownError";
          msg = "Module imports can't be nested lists";
        };
      }
    );

    # The same on the raw parametric path, where an element naming the user
    # emits each element on its own: the list is split once, never twice.
    test-nested-list-errors-parametric = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users = users;
        den.aspects.x =
          { host, ... }:
          {
            nixos = [
              [ (m "a") ]
              (
                { user, ... }:
                {
                  boot.kernelParams = [ "lk-u-${user.name}" ];
                }
              )
            ];
          };
        den.aspects.igloo.includes = [ den.aspects.x ];
        expr = ours igloo;
        expectedError = {
          type = "ThrownError";
          msg = "Module imports can't be nested lists";
        };
      }
    );

    test-hm-control-attrset = hmCell (_: {
      den.aspects.tux.homeManager.home.sessionVariables = {
        LK_a = "a";
        LK_b = "b";
      };
      expected = {
        tux = {
          LK_a = "a";
          LK_b = "b";
        };
        pingu = { };
      };
    });

    test-hm-user-own-aspect = hmCell (_: {
      den.aspects.tux.homeManager = [
        (h "a")
        (h "b")
      ];
      expected = {
        tux = {
          LK_a = "a";
          LK_b = "b";
        };
        pingu = { };
      };
    });

    test-hm-declared = hmCell (
      { den, ... }:
      {
        den.aspects.x.homeManager = [
          (h "a")
          (h "b")
        ];
        den.aspects.tux.includes = [ den.aspects.x ];
        expected = {
          tux = {
            LK_a = "a";
            LK_b = "b";
          };
          pingu = { };
        };
      }
    );

    test-hm-multi-file = hmCell (
      { den, ... }:
      {
        imports = [
          {
            den.aspects.x.homeManager = [
              (h "a")
              (h "b")
            ];
          }
          { den.aspects.x.homeManager = h "c"; }
        ];
        den.aspects.tux.includes = [ den.aspects.x ];
        expected = {
          tux = {
            LK_a = "a";
            LK_b = "b";
            LK_c = "c";
          };
          pingu = { };
        };
      }
    );

    # Control for the next cell: one module on the same shape.
    test-hm-fan-control = hmCell (
      { den, ... }:
      {
        den.aspects.a1.lk.homeManager.home.sessionVariables = {
          LK_a = "a";
          LK_b = "b";
        };
        den.aspects.par = fanned den.aspects.a1.lk;
        den.aspects.tux.includes = [ den.aspects.par ];
        expected = {
          tux = {
            LK_a = "a";
            LK_b = "b";
          };
          pingu = { };
        };
      }
    );

    test-hm-fan-nested = hmCell (
      { den, ... }:
      {
        den.aspects.a1.lk.homeManager = [
          (h "a")
          (h "b")
        ];
        den.aspects.par = fanned den.aspects.a1.lk;
        den.aspects.tux.includes = [ den.aspects.par ];
        expected = {
          tux = {
            LK_a = "a";
            LK_b = "b";
          };
          pingu = { };
        };
      }
    );
  };
}
