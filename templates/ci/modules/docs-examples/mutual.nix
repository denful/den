{ inputs, lib, ... }:
let
  evaluateWith =
    moduleLib: modules:
    (lib.evalModules {
      specialArgs = {
        inputs = { inherit (inputs) den nixpkgs home-manager; };
        lib = moduleLib;
      };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  evaluate = evaluateWith lib;
  hosted =
    {
      acknowledged ? true,
      channels ? den: [ den.batteries.mutual-provider ],
    }:
    { den, lib, ... }:
    {
      den.migrations.user-host-content.acknowledged = acknowledged;
      den.default.includes = [ den.batteries.define-user ];
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";
      den.schema.user.classes = [ "homeManager" ];
      den.hosts.x86_64-linux.igloo.users = {
        tux = { };
        alice = { };
      };
      den.hosts.x86_64-linux.iceberg.users.tux = { };

      den.schema.host.includes = channels den ++ [
        {
          nixos.options.mutualProbe = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
          };
        }
      ];

      den.aspects.igloo = {
        provides.to-users =
          { user, ... }:
          {
            homeManager.programs.vim.enable = true;
            homeManager.home.sessionVariables.RECEIVED_FOR = user.name;
          };
        provides.alice.homeManager.programs.tmux.enable = true;
      };
      den.aspects.tux = {
        provides.igloo.nixos.mutualProbe = [ "named" ];
        provides.to-hosts =
          { host, ... }:
          {
            nixos.mutualProbe = [ "shared" ];
            nixos.environment.etc."from-tux".text = host.name;
          };
        nixos.mutualProbe = [ "untargeted" ];
      };
      den.aspects.alice.nixos.mutualProbe = [ "alice" ];
    };
  standalone =
    { den, ... }:
    {
      den.default.includes = [ den.batteries.define-user ];
      den.default.homeManager.home.stateVersion = "25.11";
      den.homes.x86_64-linux."tux@igloo" = { };
      den.homes.x86_64-linux."tux@iceberg" = { };

      den.aspects.tux = {
        homeManager.programs.vim.enable = true;
        provides.igloo.homeManager.programs.helix.enable = true;
        provides.iceberg.homeManager.programs.emacs.enable = true;
      };
    };
  host = cfg: name: cfg.flake.nixosConfigurations.${name}.config;
  hostResults =
    cfg:
    lib.genAttrs [ "igloo" "iceberg" ] (
      name:
      let
        os = host cfg name;
      in
      {
        probe = lib.sort builtins.lessThan os.mutualProbe;
        homes = lib.mapAttrs (_: home: {
          vim = home.programs.vim.enable;
          tmux = home.programs.tmux.enable;
        }) os.home-manager.users;
      }
    );
  run = mode: hostResults (evaluate [ (hosted mode) ]);
  transitionModule = hosted {
    acknowledged = false;
    channels = _: [ ];
  };
  warningPrefix = "den: igloo receives nixos content only through den's transition default";
  # Turn only the expected warning into a catchable error for this cell.
  captureWarning = lib // {
    warn =
      message: value:
      if lib.hasPrefix warningPrefix message then throw message else lib.warn message value;
  };
  expectedHosts = igloo: iceberg: {
    igloo = {
      probe = igloo;
      homes = {
        tux = {
          vim = true;
          tmux = false;
        };
        alice = {
          vim = true;
          tmux = true;
        };
      };
    };
    iceberg = {
      probe = iceberg;
      homes.tux = {
        vim = false;
        tmux = false;
      };
    };
  };
  noAcceptance = _: [ ];
  everyone = den: [ den.batteries.user-aspects ];
  onlyTux = den: [ (den.batteries.user-aspects { users = [ "tux" ]; }) ];
  both = den: [
    den.batteries.mutual-provider
    den.batteries.user-aspects
  ];
  everyoneExpected =
    expectedHosts
      [ "alice" "named" "shared" "untargeted" ]
      [ "shared" "untargeted" ];
  homeResults =
    modules:
    lib.mapAttrs (_: result: {
      vim = result.config.programs.vim.enable;
      helix = result.config.programs.helix.enable;
      emacs = result.config.programs.emacs.enable;
      git = result.config.programs.git.enable;
    }) (evaluate ([ standalone ] ++ modules)).flake.homeConfigurations;
  homesExpected = {
    "tux@igloo" = {
      vim = true;
      helix = true;
      emacs = false;
      git = false;
    };
    "tux@iceberg" = {
      vim = true;
      helix = false;
      emacs = true;
      git = false;
    };
  };
in
{
  flake.tests.docs-mutual = {
    test-explicit-mutual = {
      expr = run { };
      expected = expectedHosts [ "named" "shared" ] [ "shared" ];
    };
    test-no-acceptance-keeps-host-pool-empty = {
      expr = run { channels = noAcceptance; };
      expected = expectedHosts [ ] [ ];
    };
    test-transition-delivers-all = {
      expr = run {
        acknowledged = false;
        channels = noAcceptance;
      };
      expected = everyoneExpected;
    };
    test-filter-applies-after-acknowledgement = {
      expr = [
        (run { channels = onlyTux; })
        (run {
          channels = onlyTux;
          acknowledged = false;
        })
      ];
      expected = [
        (expectedHosts [ "named" "shared" "untargeted" ] [ "shared" "untargeted" ])
        everyoneExpected
      ];
    };
    test-user-aspects-and-mutual-do-not-duplicate = {
      expr = [
        (run { channels = everyone; })
        (run { channels = both; })
      ];
      expected = [
        everyoneExpected
        everyoneExpected
      ];
    };
    test-function-arguments-name-the-receiver = {
      expr =
        let
          cfg = evaluate [ (hosted { }) ];
          igloo = host cfg "igloo";
          iceberg = host cfg "iceberg";
        in
        {
          hosts = map (os: os.environment.etc.from-tux.text) [
            igloo
            iceberg
          ];
          users = map (name: igloo.home-manager.users.${name}.home.sessionVariables.RECEIVED_FOR) [
            "alice"
            "tux"
          ];
        };
      expected = {
        hosts = [
          "igloo"
          "iceberg"
        ];
        users = [
          "alice"
          "tux"
        ];
      };
    };
    test-user-provides-do-not-reach-siblings = {
      expr =
        (host (evaluate [
          (hosted { })
          { den.aspects.tux.provides.alice.homeManager.programs.git.enable = true; }
        ]) "igloo").home-manager.users.alice.programs.git.enable;
      expected = false;
    };
    test-both-transition-paths-must-be-excluded = {
      expr =
        map
          (
            which:
            hostResults (evaluate [
              transitionModule
              (
                { den, ... }:
                {
                  den.schema.host.excludes = map (name: den.batteries.${name}) which;
                }
              )
            ])
          )
          [
            [ "mutual-provider" ]
            [ "user-aspects" ]
            [
              "mutual-provider"
              "user-aspects"
            ]
          ];
      expected = [
        everyoneExpected
        (expectedHosts [ "named" "shared" ] [ "shared" ])
        (expectedHosts [ ] [ ])
      ];
    };
    test-transition-warning = {
      expr = (host (evaluateWith captureWarning [ transitionModule ]) "igloo").mutualProbe;
      expectedError = {
        type = "ThrownError";
        msg = warningPrefix;
      };
    };
    test-standalone-host-specific-settings = {
      expr = [
        (homeResults [ ])
        (homeResults [ { den.migrations.user-host-content.acknowledged = true; } ])
      ];
      expected = [
        homesExpected
        homesExpected
      ];
    };
    test-standalone-does-not-receive-host-provides = {
      expr = homeResults [
        (
          { den, ... }:
          {
            den.default.nixos.system.stateVersion = "25.11";
            den.hosts.x86_64-linux.igloo.users.tux.classes = [ "homeManager" ];
            den.aspects.igloo.provides.tux.homeManager.programs.git.enable = true;
            den.aspects.tux.includes = [ den.batteries.host-aspects ];
          }
        )
      ];
      expected = homesExpected;
    };
  };
}
