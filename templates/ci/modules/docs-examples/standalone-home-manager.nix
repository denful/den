# Examples from docs/src/content/docs/hosts-and-users/standalone-home-manager.mdx.
{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  getHome = config: name: config.flake.homeConfigurations.${name};
  hasActivation = home: lib.hasSuffix ".drv" home.activationPackage.drvPath;
  setUpHome =
    { den, ... }:
    {
      den.default.homeManager.home.stateVersion = "25.11";
      den.default.includes = [ den.batteries.define-user ];
    };
  plainHome.den.homes.x86_64-linux.tux = { };
  boundHomes = {
    den.hosts.x86_64-linux.igloo.users.tux = { };
    den.hosts.x86_64-linux.work.class = "external";
    den.homes.x86_64-linux.tux = { };
    den.homes.x86_64-linux."tux@igloo" = { };
    den.homes.x86_64-linux."tux@work" = { };
    den.homes.x86_64-linux."tux@unknown" = { };
    den.aspects.tux.homeManager =
      {
        osConfig ? null,
        ...
      }:
      {
        home.sessionVariables.OS_HOSTNAME =
          if osConfig == null then "unmanaged" else osConfig.networking.hostName;
      };
  };
  homeBindingValues =
    additional:
    let
      config = evaluate (
        [
          setUpHome
          boundHomes
        ]
        ++ additional
      );
    in
    lib.genAttrs [ "tux" "tux@igloo" "tux@work" "tux@unknown" ] (
      name: (getHome config name).config.home.sessionVariables.OS_HOSTNAME
    );
in
{
  flake.tests.docs-standalone-home-manager = {
    test-quick-start-activation =
      let
        config = evaluate [
          setUpHome
          plainHome
          {
            den.aspects.tux.homeManager =
              { pkgs, ... }:
              {
                programs.fish.enable = true;
                home.packages = [ pkgs.htop ];
              };
          }
        ];
        home = getHome config "tux";
      in
      {
        expr = {
          activation = hasActivation home;
          inherit (home.config.home) username homeDirectory;
          fish = home.config.programs.fish.enable;
          htop = builtins.any (pkg: lib.getName pkg == "htop") home.config.home.packages;
        };
        expected = {
          activation = true;
          username = "tux";
          homeDirectory = "/home/tux";
          fish = true;
          htop = true;
        };
      };

    test-explicit-user-options-activation =
      let
        config = evaluate [
          plainHome
          {
            den.aspects.tux.homeManager.home = {
              stateVersion = "25.11";
              username = "tux";
              homeDirectory = "/home/tux";
            };
          }
        ];
      in
      {
        expr = hasActivation (getHome config "tux");
        expected = true;
      };

    test-output-keys =
      let
        config = evaluate [
          plainHome
          {
            den.homes.x86_64-linux.pingu = { };
            den.homes.aarch64-linux.pingu = { };
            den.homes.aarch64-darwin.tux.intoAttr = [
              "homeConfigurations"
              "tux@mac"
            ];
          }
        ];
      in
      {
        expr = {
          keys = builtins.attrNames config.flake.homeConfigurations;
          raw = config.den.homes.x86_64-linux.pingu.intoAttr;
        };
        expected = {
          keys = [
            "pingu@aarch64-linux"
            "pingu@x86_64-linux"
            "tux"
            "tux@mac"
          ];
          raw = [
            "homeConfigurations"
            "pingu"
          ];
        };
      };

    test-os-config-without-hostname-battery = {
      expr = homeBindingValues [ ];
      expected = {
        tux = "unmanaged";
        "tux@igloo" = "nixos";
        "tux@work" = "unmanaged";
        "tux@unknown" = "unmanaged";
      };
    };

    test-os-config-with-hostname-battery = {
      expr = homeBindingValues [
        (
          { den, ... }:
          {
            den.aspects.igloo.includes = [ den.batteries.hostname ];
          }
        )
      ];
      expected = {
        tux = "unmanaged";
        "tux@igloo" = "igloo";
        "tux@work" = "unmanaged";
        "tux@unknown" = "unmanaged";
      };
    };

    test-shared-aspect =
      let
        config = evaluate [
          setUpHome
          plainHome
          {
            den.default.nixos.system.stateVersion = "25.11";
            den.hosts.x86_64-linux.igloo.users.tux.classes = [
              "user"
              "homeManager"
            ];
            den.aspects.tux = {
              homeManager.programs.git.enable = true;
              user.extraGroups = [ "wheel" ];
            };
          }
        ];
        host = config.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          standaloneGit = (getHome config "tux").config.programs.git.enable;
          integratedGit = host.home-manager.users.tux.programs.git.enable;
          groups = host.users.users.tux.extraGroups;
        };
        expected = {
          standaloneGit = true;
          integratedGit = true;
          groups = [ "wheel" ];
        };
      };
  };

  flake.tests.docs-standalone-home-manager-nix-unit.test-missing-state-version = {
    expr =
      (getHome (evaluate [
        plainHome
        {
          den.aspects.tux.homeManager.home = {
            username = "tux";
            homeDirectory = "/home/tux";
          };
        }
      ]) "tux").activationPackage.drvPath;
    expectedError = {
      type = "ThrownError";
      msg = "was accessed but has no value defined";
    };
  };
}
