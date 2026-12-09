# Backs docs/src/content/docs/reference/flake-outputs.mdx. Cells evaluate on den's real
# defaults (plain evalModules, no denTest, no flake-parts).
{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        {
          den.default.nixos.system.stateVersion = "25.11";
          den.default.homeManager.home.stateVersion = "25.11";
          den.default.darwin.system.stateVersion = 6;
        }
      ]
      ++ modules;
    }).config;
  names = builtins.attrNames;
in
{
  flake.tests.docs-reference-output = {
    test-default-paths = {
      expr =
        let
          cfg = evaluate [
            (
              { den, ... }:
              {
                den.hosts.x86_64-linux.igloo = { };
                den.hosts.aarch64-darwin.apple = { };
                den.hosts.x86_64-linux.router.class = "external";
                den.homes.x86_64-linux.solo = { };
                den.homes.x86_64-linux.alice = { };
                den.homes.aarch64-linux.alice = { };
                den.default.includes = [ den.batteries.define-user ];
              }
            )
          ];
        in
        {
          intoAttr = {
            igloo = cfg.den.hosts.x86_64-linux.igloo.intoAttr;
            apple = cfg.den.hosts.aarch64-darwin.apple.intoAttr;
            router = cfg.den.hosts.x86_64-linux.router.intoAttr;
            solo = cfg.den.homes.x86_64-linux.solo.intoAttr;
          };
          nixos = names cfg.flake.nixosConfigurations;
          darwin = names cfg.flake.darwinConfigurations;
          homes = names cfg.flake.homeConfigurations;
        };
      expected = {
        intoAttr = {
          igloo = [
            "nixosConfigurations"
            "igloo"
          ];
          apple = [
            "darwinConfigurations"
            "apple"
          ];
          router = [ ];
          solo = [
            "homeConfigurations"
            "solo"
          ];
        };
        nixos = [ "igloo" ];
        darwin = [ "apple" ];
        homes = [
          "alice@aarch64-linux"
          "alice@x86_64-linux"
          "solo"
        ];
      };
    };

    test-custom-into-attr = {
      expr =
        let
          cfg = evaluate [
            {
              den.hosts.x86_64-linux.myhost.intoAttr = [
                "nixosConfigurations"
                "custom-name"
              ];
              den.hosts.x86_64-linux.hidden.intoAttr = [ ];
            }
          ];
        in
        names cfg.flake.nixosConfigurations;
      expected = [ "custom-name" ];
    };

    test-custom-instantiate = {
      expr =
        let
          cfg = evaluate [
            {
              den.hosts.x86_64-linux.myhost.instantiate =
                args:
                inputs.nixpkgs.lib.nixosSystem (
                  args
                  // {
                    specialArgs = (args.specialArgs or { }) // {
                      site = "example.com";
                    };
                  }
                );
              den.aspects.myhost.nixos =
                { site, ... }:
                {
                  environment.etc.site.text = site;
                };
            }
          ];
        in
        cfg.flake.nixosConfigurations.myhost.config.environment.etc.site.text;
      expected = "example.com";
    };

    test-main-module-build = {
      expr =
        let
          cfg = evaluate [
            {
              den.hosts.x86_64-linux.igloo.users.tux = { };
              den.aspects.igloo = {
                nixos.environment.etc.own.text = "host";
                provides.to-users.nixos.environment.etc.to-users.text = "from to-users";
              };
            }
          ];
          host = cfg.den.hosts.x86_64-linux.igloo;
          built = host.instantiate {
            modules = [
              host.mainModule
              { nixpkgs.hostPlatform = lib.mkDefault host.system; }
            ];
          };
          etcOf =
            c:
            lib.filterAttrs (
              n: _:
              builtins.elem n [
                "own"
                "to-users"
              ]
            ) c.environment.etc;
        in
        {
          mainModule = lib.mapAttrs (_: v: v.text) (etcOf built.config);
          flake = lib.mapAttrs (_: v: v.text) (etcOf cfg.flake.nixosConfigurations.igloo.config);
        };
      expected = {
        mainModule = {
          own = "host";
          to-users = "from to-users";
        };
        flake = {
          own = "host";
          to-users = "from to-users";
        };
      };
    };

    test-home-main-module-build = {
      expr =
        let
          cfg = evaluate [
            (
              { den, ... }:
              {
                den.homes.x86_64-linux.solo = { };
                den.aspects.solo = {
                  includes = [ den.batteries.define-user ];
                  homeManager.home.sessionVariables.FROM = "solo";
                };
              }
            )
          ];
          home = cfg.den.homes.x86_64-linux.solo;
        in
        (home.instantiate {
          pkgs = home.pkgs;
          modules = [ home.mainModule ];
        }).config.home.sessionVariables.FROM;
      expected = "solo";
    };

    test-den-systems = {
      expr = {
        derived =
          (evaluate [
            {
              den.hosts.x86_64-linux.igloo = { };
              den.homes.aarch64-linux.solo = { };
            }
          ]).den.systems;
        none = (evaluate [ ]).den.systems == lib.systems.flakeExposed;
        explicit = (evaluate [ { den.systems = [ "x86_64-linux" ]; } ]).den.systems;
      };
      expected = {
        derived = [
          "x86_64-linux"
          "aarch64-linux"
        ];
        none = true;
        explicit = [ "x86_64-linux" ];
      };
    };

    test-flake-outputs-exports = {
      expr = names inputs.den.flakeOutputs;
      expected = [
        "all"
        "apps"
        "checks"
        "darwinConfigurations"
        "devShells"
        "flake"
        "homeConfigurations"
        "legacyPackages"
        "nixosConfigurations"
        "packages"
        "tests"
      ];
    };

    test-own-flake-option = {
      expr =
        let
          cfg = evaluate [
            (
              { den, ... }:
              {
                den.aspects.extra.flake.flake.custom = "value";
                den.schema.flake.includes = [ den.aspects.extra ];
              }
            )
          ];
        in
        cfg.flake.custom;
      expected = "value";
    };

    test-host-name-on-two-systems = {
      expr =
        let
          cfg = evaluate [
            {
              den.hosts.x86_64-linux.igloo = { };
              den.hosts.aarch64-linux.igloo = { };
            }
          ];
        in
        {
          raw = cfg.den.hosts.x86_64-linux.igloo.intoAttr;
          published = names cfg.flake.nixosConfigurations;
        };
      expected = {
        raw = [
          "nixosConfigurations"
          "igloo"
        ];
        published = [
          "igloo@aarch64-linux"
          "igloo@x86_64-linux"
        ];
      };
    };

    test-all-excludes-flake = {
      expr = builtins.length inputs.den.flakeOutputs.all.imports;
      expected = 9;
    };
  };
}
