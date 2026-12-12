{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        { den.default.nixos.system.stateVersion = "25.11"; }
      ]
      ++ modules;
    }).config;
  output = cfg: name: cfg.flake.nixosConfigurations.${name}.config;
  features =
    which:
    evaluate [
      (
        { den, ... }:
        {
          den.hosts.x86_64-linux.igloo = { };
          den.aspects.igloo.includes = [
            {
              base = den.aspects.bundle;
              parent = den.aspects.features;
              bundle = den.aspects.features._;
              alias = den.aspects.features.provides;
              leaf = den.aspects.features.graphics.debug;
              legacy = den.aspects.features.legacy;
              legacyAlias = den.aspects.features._.legacy;
            }
            .${which}
          ];
          den.aspects.bundle = {
            nixos.environment.etc.owned.text = "yes";
            includes = [
              { nixos.environment.etc.static.text = "yes"; }
              (
                { host, ... }:
                {
                  nixos.environment.etc.scope.text = host.name;
                }
              )
              (
                { home, ... }:
                {
                  nixos.environment.etc.only-home.text = home.name;
                }
              )
            ];
          };
          den.aspects.features = {
            nixos.environment.etc.feature-parent.text = "yes";
            graphics = {
              nixos.environment.etc.feature-direct.text = "yes";
              debug.nixos.environment.etc.feature-deeper.text = "yes";
            };
            provides.legacy.nixos.environment.etc.feature-legacy.text = "yes";
          };
        }
      )
    ];
  gpu =
    typed:
    evaluate [
      (
        { den, lib, ... }:
        {
          den.hosts.x86_64-linux.igloo.gpu = "nvidia";
          den.hosts.x86_64-linux.laptop = { };
          den.hosts.x86_64-linux.other.gpu = "amd";
          den.schema.host = {
            includes = [ den.aspects.graphics ];
          }
          // lib.optionalAttrs typed {
            options.gpu = lib.mkOption {
              type = lib.types.nullOr lib.types.str;
              default = null;
            };
          };
          den.aspects.graphics =
            { host, ... }:
            lib.optionalAttrs ((host.gpu or null) == "nvidia") {
              nixos.services.xserver.videoDrivers = [ "nvidia" ];
            };
        }
      )
    ];
in
{
  flake.tests.docs-explanation-aspects = {
    test-nix-functor = {
      expr =
        let
          counter = {
            value = 42;
            __functor = self: n: self.value + n;
          };
        in
        counter 8;
      expected = 50;
    };

    test-includes-and-class-output = {
      expr =
        let
          etc = (output (features "base") "igloo").environment.etc;
        in
        {
          owned = etc.owned.text;
          static = etc.static.text;
          scope = etc.scope.text;
          missingContext = etc ? only-home;
        };
      expected = {
        owned = "yes";
        static = "yes";
        scope = "igloo";
        missingContext = false;
      };
    };

    test-nested-inclusion = {
      expr =
        map
          (
            which:
            builtins.filter (lib.hasPrefix "feature-") (
              builtins.attrNames (output (features which) "igloo").environment.etc
            )
          )
          [
            "parent"
            "bundle"
            "alias"
            "leaf"
            "legacy"
            "legacyAlias"
          ];
      expected = [
        [ "feature-parent" ]
        [ "feature-direct" ]
        [ "feature-direct" ]
        [ "feature-deeper" ]
        [ "feature-legacy" ]
        [ "feature-legacy" ]
      ];
    };

    test-freeform-and-typed-metadata = {
      expr =
        map
          (
            typed:
            let
              cfg = gpu typed;
            in
            {
              matches = map (name: builtins.elem "nvidia" (output cfg name).services.xserver.videoDrivers) [
                "igloo"
                "laptop"
                "other"
              ];
              defaultKey = cfg.den.hosts.x86_64-linux.laptop ? gpu;
              defaultValue = cfg.den.hosts.x86_64-linux.laptop.gpu or null;
            }
          )
          [
            false
            true
          ];
      expected = [
        {
          matches = [
            true
            false
            false
          ];
          defaultKey = false;
          defaultValue = null;
        }
        {
          matches = [
            true
            false
            false
          ];
          defaultKey = true;
          defaultValue = null;
        }
      ];
    };

    test-explicit-aspect-call-and-resolve = {
      expr =
        let
          cfg = features "base";
          host = cfg.den.hosts.x86_64-linux.igloo;
          bind = cfg.den.aspects.bundle { inherit host; };
          module = cfg.den.lib.aspects.resolve "nixos" bind;
          standalone = inputs.nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            modules = [ module ];
          };
          etc = standalone.config.environment.etc;
        in
        {
          selected = etc.scope.text;
          owned = etc.owned.text;
          static = etc.static.text;
          missingContext = etc ? only-home;
        };
      expected = {
        selected = "igloo";
        owned = "yes";
        static = "yes";
        missingContext = false;
      };
    };

    test-generated-aspect-stub = {
      expr =
        let
          cfg = evaluate [
            {
              den.hosts.x86_64-linux.igloo.users.tux.classes = [ "homeManager" ];
              den.homes.x86_64-linux.alice = { };
              den.users.unassigned.editor = "vim";
            }
          ];
        in
        {
          host = cfg.den.aspects.igloo ? nixos;
          user = cfg.den.aspects.tux ? homeManager;
          home = cfg.den.aspects.alice ? homeManager;
          registry = cfg.den.aspects ? unassigned;
        };
      expected = {
        host = true;
        user = true;
        home = true;
        registry = false;
      };
    };
  };
}
