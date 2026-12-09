# Examples and option-default checks for docs/src/content/docs/hosts-and-users/declaring-hosts-and-users.mdx.
{
  denTest,
  inputs,
  lib,
  ...
}:
{
  flake.tests.docs-declare-hosts = {
    # Host Declaration & built-in class defaults (nixos, darwin, external, flat form).
    # Asserts published output keys for both linux and darwin hosts, and that hostName is
    # entity data only (networking.hostName stays "nixos" without den.batteries.hostname).
    test-host-declaration-defaults = denTest (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux.laptop.users.alice = { };
        den.hosts.aarch64-darwin.mac = {
          users.alice = { };
          brew.apps = [ "iterm2" ];
        };
        den.hosts.x86_64-linux.work-pc.class = "external";
        den.hosts.flat-box = {
          system = "x86_64-linux";
          users.alice = { };
        };

        expr =
          let
            laptop = den.hosts.x86_64-linux.laptop;
            mac = den.hosts.aarch64-darwin.mac;
            workPc = den.hosts.x86_64-linux.work-pc;
            flatBox = den.hosts.x86_64-linux.flat-box;
          in
          {
            laptop = {
              inherit (laptop)
                name
                hostName
                system
                class
                intoAttr
                ;
              aspectIsAttrs = builtins.isAttrs laptop.aspect;
              hasNixosOut = config.flake.nixosConfigurations ? laptop;
              osHostName = config.flake.nixosConfigurations.laptop.config.networking.hostName;
            };
            mac = {
              inherit (mac)
                name
                system
                class
                intoAttr
                ;
              brewApps = mac.brew.apps;
              hasDarwinOut = config.flake.darwinConfigurations ? mac;
            };
            workPc = {
              inherit (workPc) class intoAttr;
              hasNixosOut = config.flake.nixosConfigurations ? work-pc;
            };
            flatBox = {
              inherit (flatBox) name system class;
              hasNixosOut = config.flake.nixosConfigurations ? flat-box;
            };
          };
        expected = {
          laptop = {
            name = "laptop";
            hostName = "laptop";
            system = "x86_64-linux";
            class = "nixos";
            intoAttr = [
              "nixosConfigurations"
              "laptop"
            ];
            aspectIsAttrs = true;
            hasNixosOut = true;
            osHostName = "nixos";
          };
          mac = {
            name = "mac";
            system = "aarch64-darwin";
            class = "darwin";
            intoAttr = [
              "darwinConfigurations"
              "mac"
            ];
            brewApps = [ "iterm2" ];
            hasDarwinOut = true;
          };
          workPc = {
            class = "external";
            intoAttr = [ ];
            hasNixosOut = false;
          };
          flatBox = {
            name = "flat-box";
            system = "x86_64-linux";
            class = "nixos";
            hasNixosOut = true;
          };
        };
      }
    );

    # User Declaration & User options (plain evalModules so denTest's mkDefault [ "homeManager" ]
    # does not mask Den's real default `classes = [ "user" ]` from nix/lib/entities/host.nix:172).
    test-user-declaration =
      let
        eval = lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            {
              den.hosts.x86_64-linux.laptop = {
                users.alice = { };
                users.bob.classes = [
                  "homeManager"
                  "hjem"
                ];
              };
            }
          ];
        };
        inherit (eval.config.den.hosts.x86_64-linux.laptop.users) alice bob;
      in
      {
        expr = {
          alice = {
            inherit (alice) name userName classes;
            hostName = alice.host.name;
            aspectIsAttrs = builtins.isAttrs alice.aspect;
          };
          bob = {
            inherit (bob) name userName classes;
          };
        };
        expected = {
          alice = {
            name = "alice";
            userName = "alice";
            classes = [ "user" ];
            hostName = "laptop";
            aspectIsAttrs = true;
          };
          bob = {
            name = "bob";
            userName = "bob";
            classes = [
              "homeManager"
              "hjem"
            ];
          };
        };
      };

    # Shared users: den.users merges with host listings via Nix priorities.
    test-shared-users = denTest (
      { den, ... }:
      {
        den.users.tux.shell = lib.mkDefault "zsh";
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg.users.tux.shell = "fish";

        expr = {
          igloo = den.hosts.x86_64-linux.igloo.users.tux.shell;
          iceberg = den.hosts.x86_64-linux.iceberg.users.tux.shell;
        };
        expected = {
          igloo = "zsh";
          iceberg = "fish";
        };
      }
    );

    # Standalone Homes: same-named homes across two systems automatically qualify published
    # output keys with @<system> (both linux and darwin keys present), while user@host binds
    # the declared host's user and receives osConfig via the wrapped instantiate default.
    test-standalone-homes = denTest (
      { den, config, ... }:
      {
        den.default.includes = [ den.batteries.define-user ];
        den.hosts.x86_64-linux.igloo.users.tux.shell = "fish";
        den.aspects.igloo.includes = [ den.batteries.hostname ];
        den.users.alice.shell = "zsh";

        den.homes.x86_64-linux.alice = { };
        den.homes.aarch64-darwin.alice = { };
        den.homes.x86_64-linux."tux@igloo" = { };

        den.aspects.tux.homeManager =
          {
            osConfig ? null,
            ...
          }:
          {
            home.sessionVariables.OS_HOST = if osConfig == null then "none" else osConfig.networking.hostName;
          };

        expr =
          let
            aliceLinux = den.homes.x86_64-linux.alice;
            aliceMac = den.homes.aarch64-darwin.alice;
            tuxIgloo = den.homes.x86_64-linux."tux@igloo";
          in
          {
            publishedKeys = builtins.sort (a: b: a < b) (builtins.attrNames config.flake.homeConfigurations);
            aliceLinux = {
              inherit (aliceLinux)
                name
                userName
                hostName
                system
                class
                intoAttr
                ;
              userShell = aliceLinux.user.shell;
              aspectIsAttrs = builtins.isAttrs aliceLinux.aspect;
            };
            aliceMac = {
              inherit (aliceMac)
                name
                userName
                hostName
                system
                intoAttr
                ;
            };
            tuxIgloo = {
              inherit (tuxIgloo) name userName hostName;
              userShell = tuxIgloo.user.shell;
              osHost = config.flake.homeConfigurations."tux@igloo".config.home.sessionVariables.OS_HOST;
            };
          };
        expected = {
          publishedKeys = [
            "alice@aarch64-darwin"
            "alice@x86_64-linux"
            "tux@igloo"
          ];
          aliceLinux = {
            name = "alice";
            userName = "alice";
            hostName = null;
            system = "x86_64-linux";
            class = "homeManager";
            intoAttr = [
              "homeConfigurations"
              "alice"
            ];
            userShell = "zsh";
            aspectIsAttrs = true;
          };
          aliceMac = {
            name = "alice";
            userName = "alice";
            hostName = null;
            system = "aarch64-darwin";
            intoAttr = [
              "homeConfigurations"
              "alice"
            ];
          };
          tuxIgloo = {
            name = "tux@igloo";
            userName = "tux";
            hostName = "igloo";
            userShell = "fish";
            osHost = "igloo";
          };
        };
      }
    );

    # Single-system standalone home keeps the plain name without @<system>.
    test-standalone-home-single-system = denTest (
      { den, config, ... }:
      {
        den.homes.x86_64-linux.alice = { };

        expr = builtins.attrNames config.flake.homeConfigurations;
        expected = [ "alice" ];
      }
    );

    # Base Modules: den.schema.{host,user,conf} apply options and defaults to entities.
    test-base-modules = denTest (
      { den, ... }:
      {
        den.schema.host.home-manager.enable = true;

        den.schema.user =
          { user, lib, ... }:
          {
            options.groupName = lib.mkOption { default = user.userName; };
          };

        den.schema.conf =
          { lib, ... }:
          {
            options.copyright = lib.mkOption { default = "Copy-Left"; };
          };

        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.homes.x86_64-linux.alice = { };

        expr = {
          hostHm = den.hosts.x86_64-linux.igloo.home-manager.enable;
          hostCopyright = den.hosts.x86_64-linux.igloo.copyright;
          userGroup = den.hosts.x86_64-linux.igloo.users.tux.groupName;
          userCopyright = den.hosts.x86_64-linux.igloo.users.tux.copyright;
          homeCopyright = den.homes.x86_64-linux.alice.copyright;
        };
        expected = {
          hostHm = true;
          hostCopyright = "Copy-Left";
          userGroup = "tux";
          userCopyright = "Copy-Left";
          homeCopyright = "Copy-Left";
        };
      }
    );

    # Freeform Schema: custom host attribute read inside an aspect with a real NixOS option.
    test-freeform-host-attr-in-aspect = denTest (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux.laptop = {
          users.alice = { };
          gpu = "nvidia";
        };

        den.aspects.laptop.includes = [
          (
            { host, ... }:
            lib.optionalAttrs (host ? gpu) {
              nixos.services.xserver.videoDrivers = [ host.gpu ];
            }
          )
        ];

        expr = config.flake.nixosConfigurations.laptop.config.services.xserver.videoDrivers;
        expected = [ "nvidia" ];
      }
    );
  };
}
