{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  nixos = cfg: host: cfg.flake.nixosConfigurations.${host}.config;
  common =
    { den, ... }:
    {
      den.default.includes = [ den.batteries.define-user ];
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";
      den.schema.user.classes = [
        "user"
        "homeManager"
      ];

      den.hosts.x86_64-linux.igloo.users = {
        tux = { };
        pingu = { };
      };
      den.hosts.x86_64-linux.iceberg.users.tux = { };
    };
  gitFlags =
    cfg:
    map (target: (nixos cfg target.host).home-manager.users.${target.user}.programs.git.enable) [
      {
        host = "igloo";
        user = "tux";
      }
      {
        host = "igloo";
        user = "pingu";
      }
      {
        host = "iceberg";
        user = "tux";
      }
    ];
  provideGit = {
    den.aspects.igloo.provides.to-users.homeManager.programs.git.enable = true;
  };
  selectGit =
    { den, lib, ... }:
    {
      den.aspects.git.homeManager.programs.git.enable = true;
      den.policies.git-for-selected-users =
        { host, user, ... }:
        lib.optional (host.name == "igloo" && user.name == "tux") (den.lib.policy.include den.aspects.git);
      den.schema.user.includes = [ den.policies.git-for-selected-users ];
    };
  hostChanges =
    {
      acknowledged,
      channel ? null,
    }:
    evaluate [
      {
        den.default.nixos.system.stateVersion = "25.11";
        den.migrations.user-host-content.acknowledged = acknowledged;
        den.hosts.x86_64-linux.igloo.users.tux = { };
      }
      (
        { den, ... }:
        {
          den.aspects.igloo.includes = lib.optional (channel != null) den.batteries.${channel};
          den.aspects.tux = {
            user.extraGroups = [ "wheel" ];
            nixos.environment.etc.untargeted.text = "own";
            provides.igloo.nixos.environment.etc.targeted.text = "provided";
          };
        }
      )
    ];
  observe =
    cfg:
    let
      host = nixos cfg "igloo";
    in
    {
      account = builtins.elem "wheel" host.users.users.tux.extraGroups;
      own = host.environment.etc ? untargeted;
      provided = host.environment.etc ? targeted;
    };
  filtered =
    acknowledged:
    let
      cfg = evaluate [
        common
        (
          { den, ... }:
          {
            den.migrations.user-host-content.acknowledged = acknowledged;
            den.aspects.igloo.includes = [ (den.batteries.user-aspects { users = [ "tux" ]; }) ];
            den.aspects.tux = {
              nixos.environment.etc.tux-own.text = "own";
              provides.igloo.nixos.environment.etc.tux-named.text = "named";
              provides.to-hosts.nixos.environment.etc.tux-all.text = "all";
            };
            den.aspects.pingu.nixos.environment.etc.pingu-own.text = "own";
          }
        )
      ];
      inherit ((nixos cfg "igloo").environment) etc;
    in
    {
      own = etc ? tux-own;
      named = etc ? tux-named;
      all = etc ? tux-all;
      excludedUser = etc ? pingu-own;
    };
  readPorts =
    produce:
    (nixos (evaluate [
      {
        den.default.nixos.system.stateVersion = "25.11";
        den.hosts.x86_64-linux.igloo = { };
        den.attributes.requestedPorts.description = "Ports requested by services";
        den.aspects.igloo.nixos =
          { requestedPorts, ... }:
          {
            networking.firewall.allowedTCPPorts = requestedPorts;
          };
      }
      (lib.optionalAttrs produce { den.aspects.igloo.requestedPorts = [ 443 ]; })
    ]) "igloo").networking.firewall.allowedTCPPorts;
in
{
  flake.tests.docs-choosing-a-mechanism = {
    test-recipient-choice = {
      expr =
        map
          (
            module:
            gitFlags (evaluate [
              common
              module
            ])
          )
          [
            provideGit
            selectGit
            { den.aspects.igloo.homeManager.programs.git.enable = true; }
          ];
      expected = [
        [
          true
          true
          false
        ]
        [
          true
          false
          false
        ]
        [
          false
          false
          false
        ]
      ];
    };

    test-host-account-and-os-delivery = {
      expr = map (mode: observe (hostChanges mode)) [
        { acknowledged = false; }
        { acknowledged = true; }
        {
          acknowledged = true;
          channel = "mutual-provider";
        }
        {
          acknowledged = true;
          channel = "user-aspects";
        }
      ];
      expected = [
        {
          account = true;
          own = true;
          provided = true;
        }
        {
          account = true;
          own = false;
          provided = false;
        }
        {
          account = true;
          own = false;
          provided = true;
        }
        {
          account = true;
          own = true;
          provided = true;
        }
      ];
    };

    test-user-aspects-filter = {
      expr = map filtered [
        false
        true
      ];
      expected = [
        {
          own = true;
          named = true;
          all = true;
          excludedUser = true;
        }
        {
          own = true;
          named = true;
          all = true;
          excludedUser = false;
        }
      ];
    };

    test-quirk-data-becomes-class-config = {
      expr = map readPorts [
        false
        true
      ];
      expected = [
        [ ]
        [ 443 ]
      ];
    };
  };
}
