# Examples and integration checks for docs/src/content/docs/hosts-and-users/home-manager.mdx.
# Local stand-ins:
# - mockHjemModule stands in for inputs.hjem.nixosModules.default (typed to hjem.users.<name>.files.<path>.text).
# - mockMaidModule stands in for inputs.nix-maid.nixosModules.default (typed to users.users.<name>.maid as nullOr submodule with file.home.<path>.text).
# - taggedHmModule wraps inputs.home-manager.nixosModules.home-manager to stand in for a custom channel input.
{
  denTest,
  inputs,
  lib,
  ...
}:
let
  mockHjemModule =
    { lib, ... }:
    {
      options.hjem.users = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule {
            options.files = lib.mkOption {
              type = lib.types.attrsOf (
                lib.types.submodule {
                  options.text = lib.mkOption {
                    type = lib.types.nullOr lib.types.str;
                    default = null;
                  };
                }
              );
              default = { };
            };
          }
        );
        default = { };
      };
    };

  mockMaidModule =
    { lib, ... }:
    {
      options.users.users = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule {
            options.maid = lib.mkOption {
              type = lib.types.nullOr (
                lib.types.submodule {
                  options.file.home = lib.mkOption {
                    type = lib.types.attrsOf (
                      lib.types.submodule {
                        options.text = lib.mkOption {
                          type = lib.types.nullOr lib.types.str;
                          default = null;
                        };
                      }
                    );
                    default = { };
                  };
                }
              );
              default = null;
            };
          }
        );
      };
    };

  taggedHmModule = {
    imports = [ inputs.home-manager.nixosModules.home-manager ];
    environment.etc.hm-source.text = "custom";
  };
in
{
  flake.tests.docs-home-manager = {
    # Configuring Home Manager: homeManager class forwards to home-manager.users.<userName>.
    test-home-manager-forwards-to-user = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.alice.classes = [ "homeManager" ];
        den.aspects.alice.homeManager =
          { pkgs, ... }:
          {
            home.packages = [ pkgs.htop ];
            programs.git.enable = true;
          };

        expr = {
          hasHtop = builtins.any (p: (p.pname or "") == "htop") igloo.home-manager.users.alice.home.packages;
          gitEnabled = igloo.home-manager.users.alice.programs.git.enable;
        };
        expected = {
          hasHtop = true;
          gitEnabled = true;
        };
      }
    );

    # Opt-in activation: without homeManager in any user's classes, Home Manager is not imported.
    # Uses plain evalModules so denTest's mkDefault [ "homeManager" ] does not activate it.
    test-home-manager-inactive-without-class =
      let
        eval = lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            {
              den.default.nixos.system.stateVersion = lib.mkDefault "25.11";
              den.hosts.x86_64-linux.igloo.users.tux = { };
            }
          ];
        };
      in
      {
        expr = eval.config.flake.nixosConfigurations.igloo.config ? home-manager;
        expected = false;
      };

    # host.home-manager.enable = false gates only host-scope policies; hm-user-detect still
    # imports Home Manager and forwards homeManager for users that list the class.
    test-enable-false-still-imports = denTest (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux.igloo = {
          home-manager.enable = false;
          users.alice.classes = [ "homeManager" ];
        };
        den.aspects.alice.homeManager.programs.git.enable = true;

        expr =
          let
            cfg = config.flake.nixosConfigurations.igloo.config;
          in
          {
            enabled = den.hosts.x86_64-linux.igloo.home-manager.enable;
            imported = cfg ? home-manager;
            git = cfg.home-manager.users.alice.programs.git.enable;
          };
        expected = {
          enabled = false;
          imported = true;
          git = true;
        };
      }
    );

    # Custom HM Module: host.home-manager.module overrides the imported OS module.
    test-custom-hm-module = denTest (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux.laptop = {
          users.vic.classes = [ "homeManager" ];
          home-manager.module = taggedHmModule;
        };
        den.aspects.vic.homeManager.programs.git.enable = true;

        expr = {
          hmSource = config.flake.nixosConfigurations.laptop.config.environment.etc.hm-source.text;
          gitEnabled =
            config.flake.nixosConfigurations.laptop.config.home-manager.users.vic.programs.git.enable;
        };
        expected = {
          hmSource = "custom";
          gitEnabled = true;
        };
      }
    );

    # Standalone Homes: plain home, host-qualified aspect, provides.<host>, define-user/stateVersion
    # activationPackage prerequisites, and osConfig from declared host with hostname battery.
    test-standalone-homes-and-osconfig = denTest (
      { den, config, ... }:
      {
        den.default.includes = [ den.batteries.define-user ];
        den.hosts.x86_64-linux.igloo = {
          users.tux.classes = [ "user" ];
        };
        den.aspects.igloo.includes = [ den.batteries.hostname ];

        den.homes.x86_64-linux.tux = { };
        den.homes.x86_64-linux."tux@igloo" = { };

        den.aspects.tux = {
          homeManager =
            {
              osConfig ? null,
              ...
            }:
            {
              programs.git.enable = true;
              home.sessionVariables.OS_HOST = if osConfig == null then "none" else osConfig.networking.hostName;
            };
          provides.igloo.homeManager.home.sessionVariables.FROM_PROVIDE = "igloo";
        };
        den.aspects."tux@igloo".homeManager.home.sessionVariables.FROM_QUALIFIED = "igloo";

        expr =
          let
            plain = config.flake.homeConfigurations.tux.config;
            bound = config.flake.homeConfigurations."tux@igloo".config;
          in
          {
            plainUsername = plain.home.username;
            plainStateVersion = plain.home.stateVersion;
            plainActivationDrv = builtins.isString config.flake.homeConfigurations.tux.activationPackage.drvPath;
            plainGit = plain.programs.git.enable;
            plainOsHost = plain.home.sessionVariables.OS_HOST;
            plainHasQualified = plain.home.sessionVariables ? FROM_QUALIFIED;
            boundGit = bound.programs.git.enable;
            boundOsHost = bound.home.sessionVariables.OS_HOST;
            boundProvide = bound.home.sessionVariables.FROM_PROVIDE;
            boundQualified = bound.home.sessionVariables.FROM_QUALIFIED;
            iglooHasHm = config.flake.nixosConfigurations.igloo.config ? home-manager;
          };
        expected = {
          plainUsername = "tux";
          plainStateVersion = "25.11";
          plainActivationDrv = true;
          plainGit = true;
          plainOsHost = "none";
          plainHasQualified = false;
          boundGit = true;
          boundOsHost = "igloo";
          boundProvide = "igloo";
          boundQualified = "igloo";
          iglooHasHm = false;
        };
      }
    );

    # hjem: forwards hjem class to hjem.users.<userName>; host.hjem.enable alone does not activate it.
    test-hjem-integration = denTest (
      { den, config, ... }:
      {
        den.schema.host.hjem.module = mockHjemModule;

        den.hosts.x86_64-linux.laptop.users.alice.classes = [ "hjem" ];
        den.aspects.alice.hjem.files.".config/demo".text = "hi";

        # Control: setting hjem.enable = true without any user having "hjem" in classes does not import hjem.
        den.hosts.x86_64-linux.idle = {
          hjem.enable = true;
          users.bob.classes = [ "user" ];
        };

        expr = {
          laptopFile =
            config.flake.nixosConfigurations.laptop.config.hjem.users.alice.files.".config/demo".text;
          idleHasHjem = config.flake.nixosConfigurations.idle.config ? hjem;
        };
        expected = {
          laptopFile = "hi";
          idleHasHjem = false;
        };
      }
    );

    # nix-maid: forwards maid class to users.users.<userName>.maid on NixOS hosts.
    test-maid-integration = denTest (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux.laptop = {
          users.alice.classes = [ "maid" ];
          nix-maid.module = mockMaidModule;
        };
        den.aspects.alice.maid.file.home.".demo".text = "hi";

        expr = config.flake.nixosConfigurations.laptop.config.users.users.alice.maid.file.home.".demo".text;
        expected = "hi";
      }
    );

    # Multiple User Environments: listing both classes activates both without manual *.enable flags.
    test-multiple-user-environments = denTest (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux.laptop = {
          users.alice.classes = [
            "homeManager"
            "hjem"
          ];
          hjem.module = mockHjemModule;
        };
        den.aspects.alice = {
          homeManager.programs.git.enable = true;
          hjem.files.".config/demo".text = "hi";
        };

        expr = {
          hmGit = config.flake.nixosConfigurations.laptop.config.home-manager.users.alice.programs.git.enable;
          hjemFile =
            config.flake.nixosConfigurations.laptop.config.hjem.users.alice.files.".config/demo".text;
        };
        expected = {
          hmGit = true;
          hjemFile = "hi";
        };
      }
    );

    # Host-scope parametric aspects emit class-locally on the host; use provides.to-users to reach users.
    test-host-scope-vs-provides-to-users = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.alice.classes = [ "homeManager" ];

        den.aspects.igloo = {
          includes = [
            (
              { user, ... }:
              {
                homeManager.home.sessionVariables.FROM_HOST_SCOPE = user.userName;
              }
            )
          ];
          provides.to-users.homeManager.home.sessionVariables.FROM_TO_USERS = "delivered";
        };

        expr = {
          hostScopeReached = igloo.home-manager.users.alice.home.sessionVariables ? FROM_HOST_SCOPE;
          toUsersValue = igloo.home-manager.users.alice.home.sessionVariables.FROM_TO_USERS;
        };
        expected = {
          hostScopeReached = false;
          toUsersValue = "delivered";
        };
      }
    );
  };
}
