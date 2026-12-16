# Examples and behaviour rules from docs/src/content/docs/guides/custom-classes.mdx.
{
  inputs,
  denTest,
  lib,
  ...
}:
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

  mockTargetModule = {
    options.myTarget = lib.mkOption {
      type = lib.types.submodule {
        options.msg = lib.mkOption {
          type = lib.types.str;
          default = "none";
        };
      };
      default = { };
    };
  };

  mkGuarded =
    {
      importTarget,
      enableVim,
    }:
    let
      cfg = evaluate [
        (
          { den, ... }:
          {
            den.classes.optGuarded.description = "Forwards only when options.myTarget exists";
            den.classes.cfgGuarded.description = "Forwards only when programs.vim.enable is true";
            den.hosts.x86_64-linux.igloo = { };
            den.aspects.igloo = {
              nixos = {
                imports = lib.optional importTarget mockTargetModule;
                programs.vim.enable = enableVim;
              };
              includes = [
                den.batteries.hostname
                (
                  { host }:
                  den.batteries.forward {
                    each = lib.singleton true;
                    fromClass = _: "optGuarded";
                    intoClass = _: host.class;
                    intoPath = _: [ "myTarget" ];
                    fromAspect = _: host.aspect;
                    guard = { options, ... }: options ? myTarget;
                    adaptArgs = args: args // { osConfig = args.config; };
                  }
                )
                (
                  { host }:
                  den.batteries.forward {
                    each = lib.singleton true;
                    fromClass = _: "cfgGuarded";
                    intoClass = _: host.class;
                    intoPath = _: [
                      "environment"
                      "etc"
                      "vim-extra"
                    ];
                    fromAspect = _: host.aspect;
                    guard = { config, ... }: _: lib.mkIf config.programs.vim.enable;
                  }
                )
              ];
              optGuarded =
                { osConfig, ... }:
                {
                  msg = "target:${osConfig.networking.hostName}";
                };
              cfgGuarded.text = "vim-on";
            };
          }
        )
      ];
      igloo = cfg.flake.nixosConfigurations.igloo.config;
    in
    {
      hasTarget = igloo ? myTarget;
      targetMsg = if igloo ? myTarget then igloo.myTarget.msg else null;
      hasVimExtra = igloo.environment.etc ? "vim-extra";
      vimExtra = igloo.environment.etc."vim-extra".text or null;
    };

  evalReceivesOs =
    optIn:
    let
      cfg = evaluate [
        (
          { den, ... }:
          {
            den.classes.systemManager = {
              description = "system-manager configuration";
              receivesOs = optIn;
            };
            den.hosts.x86_64-linux.box = {
              class = "systemManager";
              instantiate =
                { modules, ... }:
                lib.evalModules {
                  modules = [
                    {
                      options.networking.hostName = lib.mkOption {
                        type = lib.types.str;
                        default = "unset";
                      };
                      options.nixpkgs = lib.mkOption {
                        type = lib.types.raw;
                        default = { };
                      };
                    }
                  ]
                  ++ modules;
                };
              intoAttr = [
                "systemManagerConfigurations"
                "box"
              ];
            };
            den.aspects.box.os.networking.hostName = "from-os";
          }
        )
      ];
    in
    cfg.flake.systemManagerConfigurations.box.config.networking.hostName;
in
{
  flake.tests.docs-custom-classes = {

    # Registering den.classes.container + den.lib.policy.route with intoPath and receiver = host
    # delivers user-scope container config to the host even with transition defaults acknowledged.
    test-route-custom-class-with-receiver = denTest (
      { den, igloo, ... }:
      {
        den.migrations.user-host-content.acknowledged = true;
        den.classes.container.description = "OCI container per user";
        den.policies.container-to-host =
          { host, user, ... }:
          [
            (den.lib.policy.route {
              fromClass = "container";
              intoClass = host.class;
              intoPath = [
                "virtualisation"
                "oci-containers"
                "containers"
                user.userName
              ];
              receiver = host;
            })
          ];
        den.schema.user.includes = [ den.policies.container-to-host ];
        den.hosts.x86_64-linux.igloo.users.alice = { };
        den.aspects.alice.container = {
          image = "nginx:latest";
          ports = [ "8080:80" ];
        };
        expr = {
          inherit (igloo.virtualisation.oci-containers.containers.alice) image ports;
        };
        expected = {
          image = "nginx:latest";
          ports = [ "8080:80" ];
        };
      }
    );

    # Negative: without registering den.classes.<name>, a module containing an aspect structural key
    # (like `description`) is classified as a nested aspect, so policy.route does not deliver it.
    test-unregistered-class-with-structural-key-not-routed =
      let
        run =
          register:
          (evaluate [
            (
              { den, ... }:
              {
                den.migrations.user-host-content.acknowledged = true;
                den.classes = lib.optionalAttrs register {
                  mySvc.description = "Custom service class";
                };
                den.policies.svc-to-host =
                  { host, ... }:
                  [
                    (den.lib.policy.route {
                      fromClass = "mySvc";
                      intoClass = host.class;
                      intoPath = [
                        "systemd"
                        "services"
                        "demo"
                      ];
                    })
                  ];
                den.schema.host.includes = [ den.policies.svc-to-host ];
                den.hosts.x86_64-linux.igloo = { };
                den.aspects.igloo.mySvc.description = "Demo service";
              }
            )
          ]).flake.nixosConfigurations.igloo.config.systemd.services;
      in
      {
        expr = {
          unregisteredHasDemo = (run false) ? demo;
          registeredDesc = (run true).demo.description;
        };
        expected = {
          unregisteredHasDemo = false;
          registeredDesc = "Demo service";
        };
      };

    # Negative: under acknowledged = true, omitting receiver = host keeps user-scope route out of host.
    test-route-without-receiver-stays-in-user = denTest (
      { den, igloo, ... }:
      {
        den.migrations.user-host-content.acknowledged = true;
        den.classes.container.description = "OCI container per user";
        den.policies.container-to-host =
          { host, user, ... }:
          [
            (den.lib.policy.route {
              fromClass = "container";
              intoClass = host.class;
              intoPath = [
                "virtualisation"
                "oci-containers"
                "containers"
                user.userName
              ];
            })
          ];
        den.schema.user.includes = [ den.policies.container-to-host ];
        den.hosts.x86_64-linux.igloo.users.alice = { };
        den.aspects.alice.container = {
          image = "nginx:latest";
        };
        expr = igloo.virtualisation.oci-containers.containers ? alice;
        expected = false;
      }
    );

    # Negative: policy.route refuses passing both intoPath and path.
    test-route-both-intopath-and-path-throws = denTest (
      { den, ... }:
      {
        expr = den.lib.policy.route {
          fromClass = "container";
          intoClass = "nixos";
          intoPath = [ "x" ];
          path = [ "x" ];
        };
        expectedError = {
          type = "ThrownError";
          msg = "pass either `intoPath` or `path`, not both";
        };
      }
    );

    # Negative: den.classes and den.attributes cannot share keys.
    test-classes-and-quirks-overlap-throws = denTest (
      { den, ... }:
      {
        den.classes.shared.description = "class";
        den.attributes.shared.description = "quirk";
        expr = builtins.attrNames den.attributes;
        expectedError = {
          type = "ThrownError";
          msg = "den: den.classes and den.attributes both define";
        };
      }
    );

    # Host-side forward over host.users delivers container modules without receiver or user-aspects.
    test-forward-host-side-container = denTest (
      { den, igloo, ... }:
      {
        den.migrations.user-host-content.acknowledged = true;
        den.classes.container.description = "OCI container per user";
        den.schema.host.includes = [
          (
            { host }:
            den.batteries.forward {
              each = lib.attrValues host.users;
              fromClass = _: "container";
              intoClass = _: host.class;
              intoPath = user: [
                "virtualisation"
                "oci-containers"
                "containers"
                user.userName
              ];
              fromAspect = user: user.aspect;
            }
          )
        ];
        den.hosts.x86_64-linux.igloo.users.alice = { };
        den.aspects.alice.container = {
          image = "nginx:latest";
          ports = [ "8080:80" ];
        };
        expr = {
          inherit (igloo.virtualisation.oci-containers.containers.alice) image ports;
        };
        expected = {
          image = "nginx:latest";
          ports = [ "8080:80" ];
        };
      }
    );

    # Built-in user class routes to users.users.<userName> with osConfig (tested without denTest's
    # homeManager override so real default user.classes = [ "user" ] is exercised).
    test-builtin-user-class =
      let
        cfg = evaluate [
          (
            { den, ... }:
            {
              den.hosts.x86_64-linux.igloo.users.alice = { };
              den.aspects.igloo.includes = [ den.batteries.hostname ];
              den.aspects.alice.user =
                { pkgs, osConfig, ... }:
                {
                  packages = [ pkgs.hello ];
                  extraGroups = [ "wheel" ];
                  description = "Account on ${osConfig.networking.hostName}";
                };
            }
          )
        ];
        alice = cfg.flake.nixosConfigurations.igloo.config.users.users.alice;
      in
      {
        expr = {
          inherit (alice) description extraGroups;
          hasHello = lib.any (p: lib.getName p == "hello") alice.packages;
        };
        expected = {
          description = "Account on igloo";
          extraGroups = [ "wheel" ];
          hasHello = true;
        };
      };

    # forwardTo supplies default intoClass and intoPath; omitting both throws.
    test-forward-to-defaults-and-missing-throws = denTest (
      { den, igloo, ... }:
      let
        missing =
          (builtins.head
            (den.batteries.forward {
              each = lib.singleton true;
              fromClass = _: "unregistered";
              fromAspect = _: { };
            }).includes
          ).meta.__forward.intoClass;
      in
      {
        den.classes.custom = {
          description = "Custom class with forwardTo";
          forwardTo = {
            class = "nixos";
            path = [ ];
          };
        };
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo = {
          includes = [
            (
              { host }:
              den.batteries.forward {
                each = lib.singleton true;
                fromClass = _: "custom";
                fromAspect = _: host.aspect;
              }
            )
          ];
          custom.environment.etc."from-forward-to".text = "ok";
        };
        expr = {
          text = igloo.environment.etc."from-forward-to".text;
          missingThrows = !(builtins.tryEval missing).success;
        };
        expected = {
          text = "ok";
          missingThrows = true;
        };
      }
    );

    # receivesOs defaults to false on a custom OS class and routes `os` content when true.
    test-receives-os-false-vs-true = {
      expr = {
        whenFalse = evalReceivesOs false;
        whenTrue = evalReceivesOs true;
      };
      expected = {
        whenFalse = "unset";
        whenTrue = "from-os";
      };
    };

    # Option-presence guard, config-value mkIf guard, adaptArgs, and negative (off) controls.
    test-guards-and-adapters = {
      expr = {
        bothOn = mkGuarded {
          importTarget = true;
          enableVim = true;
        };
        bothOff = mkGuarded {
          importTarget = false;
          enableVim = false;
        };
      };
      expected = {
        bothOn = {
          hasTarget = true;
          targetMsg = "target:igloo";
          hasVimExtra = true;
          vimExtra = "vim-on";
        };
        bothOff = {
          hasTarget = false;
          targetMsg = null;
          hasVimExtra = false;
          vimExtra = null;
        };
      };
    };

    # Negative: non-boolean, non-function guard return throws AssertionError.
    test-guard-invalid-return-throws = denTest (
      { den, igloo, ... }:
      {
        den.classes.gsrc.description = "Guard error test";
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo = {
          includes = [
            (
              { host }:
              den.batteries.forward {
                each = lib.singleton true;
                fromClass = _: "gsrc";
                intoClass = _: host.class;
                intoPath = _: [ ];
                fromAspect = _: host.aspect;
                guard = _: "not-a-bool";
              }
            )
          ];
          gsrc.environment.etc.g.text = "x";
        };
        expr = igloo.environment.etc ? g;
        expectedError = {
          type = "AssertionError";
          msg = "isBool res";
        };
      }
    );

    # adapterModule adds options to the temporary adapter submodule.
    test-adapter-module = denTest (
      { den, igloo, ... }:
      {
        den.classes.asrc.description = "Adapter module test";
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo = {
          includes = [
            (
              { host }:
              den.batteries.forward {
                each = lib.singleton "adapted";
                fromClass = _: "asrc";
                intoClass = _: host.class;
                intoPath =
                  item:
                  { config, ... }:
                  [
                    "environment"
                    "etc"
                    "fwd-${item}"
                  ];
                fromAspect = _: host.aspect;
                adaptArgs = args: item: args // { extraVal = "val-${item}"; };
                adapterModule = _: {
                  options.text = lib.mkOption { type = lib.types.str; };
                };
              }
            )
          ];
          asrc =
            { extraVal, ... }:
            {
              text = extraVal;
            };
        };
        expr = igloo.environment.etc."fwd-adapted".text;
        expected = "val-adapted";
      }
    );
  };
}
