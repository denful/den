# Backs docs/src/content/docs/explanation/class-modules.mdx. Cells evaluate on
# den's real defaults (plain evalModules, transition defaults on) plus the
# page's printed shared setup.
{ inputs, lib, ... }:
let
  shared = {
    den.default.nixos.system.stateVersion = "25.11";
    den.default.homeManager.home.stateVersion = "25.11";
    den.hosts.x86_64-linux.igloo.users.tux.classes = [
      "user"
      "homeManager"
    ];
  };
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        shared
      ]
      ++ modules;
    }).config;
  igloo = cfg: cfg.flake.nixosConfigurations.igloo.config;
  tuxHm = cfg: (igloo cfg).home-manager.users.tux;
  # One host gets `networks` from a policy; iceberg does not.
  networksOn =
    foo:
    { den, lib, ... }:
    {
      den.hosts.x86_64-linux.iceberg = { };
      den.policies.networks-to-host =
        { host, ... }:
        lib.optional (host.name == "igloo") (den.lib.policy.resolve { networks = [ "lan" ]; });
      den.aspects.foo = foo;
      den.schema.host.includes = [
        den.policies.networks-to-host
        den.aspects.foo
      ];
    };
  try =
    v:
    let
      r = builtins.tryEval (builtins.deepSeq v v);
    in
    if r.success then r.value else "THREW";
in
{
  flake.tests.docs-class-modules = {
    # The same value on a flat class module: igloo, where it is bound,
    # reads it.
    test-published-value-on-class-module-where-bound = {
      expr =
        (evaluate [
          (networksOn {
            nixos =
              { networks, ... }:
              {
                environment.etc.networks.text = builtins.concatStringsSep "," networks;
              };
          })
        ]).flake.nixosConfigurations.igloo.config.environment.etc.networks.text;
      expected = "lan";
    };

    # A value published by `resolve`, taken on the aspect function: igloo
    # gets it, iceberg (no `networks`) skips the aspect.
    test-published-value-on-aspect-function-skips = {
      expr =
        let
          cfg = evaluate [
            (networksOn (
              { networks, ... }:
              {
                nixos.environment.etc.networks.text = builtins.concatStringsSep "," networks;
              }
            ))
          ];
        in
        map (name: cfg.flake.nixosConfigurations.${name}.config.environment.etc.networks.text or null) [
          "igloo"
          "iceberg"
        ];
      expected = [
        "lan"
        null
      ];
    };

    test-two-layer-and-flat-agree = {
      expr =
        map
          (
            aspect:
            (igloo (evaluate [
              (
                { den, ... }:
                {
                  den.aspects.laptop = aspect;
                  den.aspects.igloo.includes = [ den.aspects.laptop ];
                }
              )
            ])).networking.hostName
          )
          [
            (
              { host, ... }:
              {
                nixos =
                  { config, pkgs, ... }:
                  {
                    networking.hostName = host.name;
                  };
              }
            )
            {
              nixos =
                {
                  host,
                  config,
                  pkgs,
                  ...
                }:
                {
                  networking.hostName = host.name;
                };
            }
          ];
      expected = [
        "igloo"
        "igloo"
      ];
    };

    test-host-and-user-fan-out = {
      expr =
        let
          cfg = evaluate [
            (
              { den, ... }:
              {
                den.hosts.x86_64-linux.igloo.users.pingu = { };
                den.aspects.accounts.nixos =
                  {
                    host,
                    user,
                    config,
                    ...
                  }:
                  {
                    users.users.${user.userName}.description = "${host.name}/${user.userName}";
                  };
                den.aspects.igloo.includes = [ den.aspects.accounts ];
              }
            )
          ];
        in
        map (u: (igloo cfg).users.users.${u}.description) [
          "tux"
          "pingu"
        ];
      expected = [
        "igloo/tux"
        "igloo/pingu"
      ];
    };

    test-home-manager-user-arg = {
      expr =
        (tuxHm (evaluate [
          {
            den.aspects.tux.homeManager =
              { user, config, ... }:
              {
                home.sessionVariables.ME = user.userName;
              };
          }
        ])).home.sessionVariables.ME;
      expected = "tux";
    };

    test-full-application = {
      expr =
        (igloo (evaluate [
          (
            { den, ... }:
            {
              den.aspects.igloo.nixos =
                { host }:
                { config, ... }:
                {
                  networking.hostName = host.name;
                };
            }
          )
        ])).networking.hostName;
      expected = "igloo";
    };

    test-flake-scope-inputs = {
      expr =
        (tuxHm (evaluate [
          (
            { den, ... }:
            {
              den.default.includes = [ den.batteries.flake-scope ];
              den.aspects.tux.includes = [ den.aspects.hello-tool ];
              den.aspects.hello-tool =
                { inputs, ... }:
                {
                  homeManager =
                    { pkgs, ... }:
                    {
                      home.sessionVariables.HELLO =
                        lib.getName
                          inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system}.hello;
                    };
                };
            }
          )
        ])).home.sessionVariables.HELLO;
      expected = "hello";
    };

    test-extra-special-args = {
      expr =
        (tuxHm (evaluate [
          {
            den.aspects.igloo.nixos.home-manager.extraSpecialArgs.site = "example.com";
            den.aspects.tux.homeManager =
              { site, ... }:
              {
                home.sessionVariables.SITE = site;
              };
          }
        ])).home.sessionVariables.SITE;
      expected = "example.com";
    };

    test-unsatisfied-entity-arg-skipped = {
      expr =
        let
          cfg = evaluate [
            {
              den.hosts.x86_64-linux.iceberg = { };
              den.aspects.iceberg.nixos =
                { user, config, ... }:
                {
                  environment.etc.who.text = user.userName;
                };
            }
          ];
        in
        cfg.flake.nixosConfigurations.iceberg.config.environment.etc ? who;
      expected = false;
    };

    test-optional-entity-arg = {
      expr =
        let
          cfg = evaluate [
            {
              den.hosts.x86_64-linux.iceberg = { };
              den.aspects.iceberg.nixos =
                {
                  user ? null,
                  config,
                  ...
                }:
                {
                  environment.etc.who.text = if user == null then "nobody" else user.userName;
                };
            }
          ];
        in
        cfg.flake.nixosConfigurations.iceberg.config.environment.etc.who.text;
      expected = "nobody";
    };

    test-collision-default-errors = {
      expr = (
        (igloo (evaluate [
          {
            den.aspects.igloo.nixos = {
              imports = [
                { _module.args.host = "from-module-args"; }
                (
                  { host, ... }:
                  {
                    environment.etc.h.text = if builtins.isAttrs host then host.name else host;
                  }
                )
              ];
            };
          }
        ])).warnings
      );
      expectedError = {
        type = "ThrownError";
        msg = "class module arg 'host' collides with module-system arg";
      };
    };

    # A kind outside the descendant relation (home on a host) is skipped silently.
    test-unrelated-kind-skipped = {
      expr =
        let
          cfg = evaluate [
            {
              den.aspects.igloo.nixos =
                { home, config, ... }:
                {
                  environment.etc.home-name.text = home.name;
                };
            }
          ];
        in
        {
          set = (igloo cfg).environment.etc ? home-name;
          warnings = builtins.filter (lib.hasInfix "den:") (igloo cfg).warnings;
        };
      expected = {
        set = false;
        warnings = [ ];
      };
    };

    # A specialArgs-only duplicate never errors or warns, under any policy.
    test-special-args-duplicate = {
      expr =
        map
          (
            policy:
            let
              cfg = evaluate [
                {
                  den.config.classModuleCollisionPolicy = policy;
                  den.hosts.x86_64-linux.igloo.instantiate =
                    args:
                    inputs.nixpkgs.lib.nixosSystem (
                      args
                      // {
                        specialArgs = (args.specialArgs or { }) // {
                          host = "special";
                        };
                      }
                    );
                  den.aspects.igloo.nixos =
                    { host, config, ... }:
                    {
                      environment.etc.h.text = if builtins.isAttrs host then host.name else host;
                    };
                }
              ];
            in
            {
              value = (igloo cfg).environment.etc.h.text;
              warnings = builtins.filter (lib.hasInfix "den:") (igloo cfg).warnings;
            }
          )
          [
            "error"
            "den-wins"
            "class-wins"
          ];
      expected = [
        {
          value = "igloo";
          warnings = [ ];
        }
        {
          value = "igloo";
          warnings = [ ];
        }
        {
          value = "special";
          warnings = [ ];
        }
      ];
    };

    # The arguments the module system actually passes a class module.
    test-module-arguments = {
      expr =
        let
          cfg = evaluate [
            {
              den.aspects.igloo.nixos =
                args@{ host, config, ... }:
                {
                  environment.etc.args.text = builtins.concatStringsSep "," (builtins.attrNames args);
                };
            }
          ];
        in
        (igloo cfg).environment.etc.args.text;
      expected = "_class,_prefix,config,host,lib,modulesPath,options,specialArgs";
    };

    # Recipe 1 with a local stand-in for the disko input.
    test-close-over-input = {
      expr =
        let
          disko.nixosModules.disko =
            { lib, ... }:
            {
              options.disko.standIn = lib.mkOption { default = "loaded"; };
            };
          cfg =
            (lib.evalModules {
              specialArgs.inputs = inputs // {
                inherit disko;
              };
              modules = [
                inputs.den.flakeModule
                shared
                (
                  { inputs, ... }:
                  {
                    den.aspects.disko.nixos = {
                      imports = [ inputs.disko.nixosModules.disko ];
                    };
                  }
                )
                (
                  { den, ... }:
                  {
                    den.aspects.igloo.includes = [ den.aspects.disko ];
                  }
                )
              ];
            }).config;
        in
        (igloo cfg).disko.standIn;
      expected = "loaded";
    };
  };
  flake.tests.docs-class-modules-nix-unit = {
    # The same value taken on the class module: iceberg fails.
    test-published-value-on-class-module-fails = {
      expr =
        (evaluate [
          (networksOn {
            nixos =
              { networks, ... }:
              {
                environment.etc.networks.text = builtins.concatStringsSep "," networks;
              };
          })
        ]).flake.nixosConfigurations.iceberg.config.environment.etc.networks.text;
      expectedError = {
        type = "EvalError";
        # Nix colours the name in the message, so match around it.
        msg = "attribute .*networks.* missing";
      };
    };

    test-missing-ellipsis = {
      expr = (
        (igloo (evaluate [
          {
            den.aspects.igloo.nixos =
              { host, config }:
              {
                networking.hostName = host.name;
              };
          }
        ])).networking.hostName
      );
      expectedError = {
        type = "TypeError";
        msg = "called with unexpected argument";
      };
    };

  };
}
