# Before, mixed, and Den-built configurations in the From Flake to Den guide.
{ inputs, lib, ... }:
let
  linux = "x86_64-linux";
  darwin = "aarch64-darwin";
  existing = {
    environment.etc.legacy.text = "kept";
    system.stateVersion = "25.11";
    boot.isContainer = true;
    fileSystems."/" = {
      device = "none";
      fsType = "tmpfs";
    };
  };
  before = lib.nixosSystem {
    system = linux;
    modules = [ existing ];
  };
  marker = {
    environment.etc.den-marker.text = "managed";
  };
  starter = {
    den.hosts.${linux}.igloo = { };
    den.aspects.igloo.nixos = marker;
  };
  evaluate =
    suppliedInputs: extra:
    (lib.evalModules {
      specialArgs.inputs = suppliedInputs;
      modules = [ inputs.den.flakeModule ] ++ extra;
    }).config;
  mixedCfg = evaluate inputs [ starter ];
  partsCfg = evaluate (inputs // { flake-parts = { }; }) [
    inputs.den.flakeOutputs.flake
    starter
  ];
  addMainModule =
    cfg:
    (lib.nixosSystem {
      system = linux;
      modules = [
        existing
        cfg.den.hosts.${linux}.igloo.mainModule
      ];
    }).config;
  newCfg = evaluate inputs [
    starter
    { den.aspects.igloo.nixos.imports = [ existing ]; }
  ];
  summarize = cfg: {
    legacy = cfg.environment.etc.legacy.text;
    marker = cfg.environment.etc.den-marker.text or null;
  };
  dart = evaluate inputs [
    {
      den.hosts.${darwin}.iceberg = { };
      den.aspects.iceberg.darwin.environment.etc.den-marker.text = "managed";
    }
  ];
  nativeDarwin = inputs.darwin.lib.darwinSystem {
    system = darwin;
    modules = [
      { system.stateVersion = 6; }
      dart.den.hosts.${darwin}.iceberg.mainModule
    ];
  };
  home =
    withClass:
    (evaluate inputs [
      starter
      (
        { den, ... }:
        {
          den.hosts.${linux}.igloo.users.tux.classes = [ "user" ] ++ lib.optional withClass "homeManager";
          den.aspects.tux.homeManager.home.stateVersion = "25.11";
          den.aspects.tux.includes = [ den.batteries.define-user ];
        }
      )
    ]).flake.nixosConfigurations.igloo.config;
  legacyWith =
    file:
    (evaluate inputs [
      starter
      file
      (
        { den, ... }:
        {
          den.hosts.${linux}.igloo.users.tux.classes = [
            "user"
            "homeManager"
          ];
          den.aspects.tux.homeManager.home.stateVersion = "25.11";
          den.aspects.tux.includes = [ den.batteries.define-user ];
        }
      )
    ]).flake.nixosConfigurations.igloo.config;
  legacy = legacyWith ./_from-flake-to-den/modules/legacy.nix;
  legacyByName = legacyWith ./_from-flake-to-den/modules/legacy-by-name.nix;
  extracted =
    (evaluate inputs [
      starter
      (
        { den, ... }:
        {
          den.hosts.${linux}.igloo.users.tux.classes = [
            "user"
            "homeManager"
          ];
          den.aspects.tux.homeManager.home.stateVersion = "25.11";
          den.aspects.tux.includes = [
            den.batteries.define-user
            den.aspects.dev-tools
          ];
          den.aspects.igloo.includes = [ den.aspects.dev-tools ];
          den.aspects.dev-tools = {
            nixos =
              { pkgs, ... }:
              {
                environment.systemPackages = [
                  pkgs.git
                  pkgs.tmux
                ];
              };
            homeManager.programs.git.enable = true;
          };
        }
      )
    ]).flake.nixosConfigurations.igloo.config;
in
{
  flake.tests.docs-from-flake-to-den = {
    test-existing-and-mixed-host = {
      expr = map summarize [
        before.config
        (addMainModule mixedCfg)
      ];
      expected = [
        {
          legacy = "kept";
          marker = null;
        }
        {
          legacy = "kept";
          marker = "managed";
        }
      ];
    };
    test-den-built-host = {
      expr = summarize newCfg.flake.nixosConfigurations.igloo.config;
      expected = {
        legacy = "kept";
        marker = "managed";
      };
    };
    test-separate-eval-with-flake-parts-input = {
      expr = summarize (addMainModule partsCfg);
      expected = {
        legacy = "kept";
        marker = "managed";
      };
    };
    test-darwin-main-module = {
      expr = nativeDarwin.config.environment.etc.den-marker.text;
      expected = "managed";
    };
    test-mixed-and-final-build-parity = {
      expr =
        (addMainModule mixedCfg).system.build.toplevel.drvPath
        == newCfg.flake.nixosConfigurations.igloo.config.system.build.toplevel.drvPath;
      expected = true;
    };
    test-legacy-import-tree = {
      expr = {
        hardware = legacy.environment.etc.from-hardware.text;
        networking = legacy.environment.etc.from-networking.text;
        homeGit = legacy.home-manager.users.tux.home.sessionVariables.LEGACY_GIT;
        group = builtins.elem "audio" legacy.users.users.tux.extraGroups;
        account = legacy.users.users.tux.isNormalUser;
      };
      expected = {
        hardware = "hardware";
        networking = "network";
        homeGit = "yes";
        group = true;
        account = true;
      };
    };
    # The form the page prints: one import-tree call per host and user name.
    test-legacy-import-tree-by-name = {
      expr = {
        hardware = legacyByName.environment.etc.from-hardware.text;
        networking = legacyByName.environment.etc.from-networking.text;
        homeGit = legacyByName.home-manager.users.tux.home.sessionVariables.LEGACY_GIT;
        group = builtins.elem "audio" legacyByName.users.users.tux.extraGroups;
        account = legacyByName.users.users.tux.isNormalUser;
      };
      expected = {
        hardware = "hardware";
        networking = "network";
        homeGit = "yes";
        group = true;
        account = true;
      };
    };
    test-extract-dev-tools = {
      expr = {
        homeGit = extracted.home-manager.users.tux.programs.git.enable;
        packages = builtins.filter (name: name == "git" || name == "tmux") (
          map lib.getName extracted.environment.systemPackages
        );
      };
      expected = {
        homeGit = true;
        packages = [
          "git"
          "tmux"
        ];
      };
    };
    test-home-manager-opt-in = {
      expr = {
        defaultHostHasHomeManager = (home false) ? home-manager;
        version = (home true).home-manager.users.tux.home.stateVersion;
        directory = (home true).home-manager.users.tux.home.homeDirectory;
      };
      expected = {
        defaultHostHasHomeManager = false;
        version = "25.11";
        directory = "/home/tux";
      };
    };
  };
}
