{ inputs, lib, ... }:
let
  evaluate =
    moreInputs: modules:
    (lib.evalModules {
      specialArgs.inputs = moreInputs;
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  plain = evaluate (removeAttrs inputs [ "flake-parts" ]) [ ];
  outputsConfig = evaluate (removeAttrs inputs [ "flake-parts" ]) [ inputs.den.flakeOutputs.all ];
  withParts = evaluate (inputs // { flake-parts = { }; }) [ ];
  inherit (plain.den.lib) policy;
  fails = value: !(builtins.tryEval (builtins.deepSeq value true)).success;
  fields = e: {
    shared = e.__shared;
    kind = e.__targetKind or null;
    includes = builtins.length e.includes;
    inherit (e) value;
  };
  expectedResolve = shared: kind: includes: {
    inherit shared kind includes;
    value.flag = true;
  };
  routingNames = [
    "apps-to-flake"
    "checks-to-flake"
    "devShells-to-flake"
    "legacyPackages-to-flake"
    "packages-to-flake"
  ];
  partsNames = [
    "packages-to-flake-parts"
    "system-to-flake-parts"
  ];
  stockNames = routingNames ++ [
    "flake-to-systems"
    "host-to-users"
    "host-to-wsl-host"
    "os-to-host"
    "system-to-hm-outputs"
    "system-to-os-outputs"
    "user-to-host"
    "wsl-to-host"
  ];
  config = evaluate inputs [
    (
      { den, ... }:
      {
        den.systems = [ "x86_64-linux" ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.dormant.intoAttr = [ ];
        den.homes.x86_64-linux.tux = { };
        den.homes.x86_64-linux.hidden.intoAttr = [ ];
        den.policies.my-policy =
          { host, ... }:
          [
            (den.lib.policy.include { nixos.environment.variables.MARKER = host.name; })
          ];
        den.aspects.igloo.includes = [ den.policies.my-policy ];
        den.aspects.tux.policies.to-host =
          { host, user, ... }:
          [
            (den.lib.policy.include.at host { nixos.environment.etc.at.text = user.name; })
          ];
        den.aspects.tux.includes = [ den.aspects.tux.policies.to-host ];
      }
    )
  ];
  output = config.flake.nixosConfigurations;
  fn = cfg: name: cfg.den.policies.${name}.fn;
in
{
  flake.tests.docs-policies = {
    test-resolve-forms = {
      expr =
        let
          bindings.flag = true;
          includes = [ { } ];
        in
        map fields [
          (policy.resolve bindings)
          (policy.resolve.shared bindings)
          (policy.resolve.to "host" bindings)
          (policy.resolve.shared.to "host" bindings)
          (policy.resolve.shared.withIncludes includes bindings)
          (policy.resolve.withIncludes includes bindings)
          (policy.resolve.to.withIncludes "host" includes bindings)
        ];
      expected = [
        (expectedResolve false null 0)
        (expectedResolve true null 0)
        (expectedResolve false "host" 0)
        (expectedResolve true "host" 0)
        (expectedResolve true null 1)
        (expectedResolve false null 1)
        (expectedResolve false "host" 1)
      ];
    };

    test-registry-and-includes = {
      expr = {
        keys = builtins.attrNames config.den.policies.my-policy;
        local = config.den.aspects.tux.policies.to-host.name;
        included = output.igloo.config.environment.variables.MARKER;
        delivered = output.igloo.config.environment.etc.at.text;
        invalid = fails (evaluate inputs [ { den.policies.invalid = 5; } ]).den.policies.invalid;
      };
      expected = {
        keys = [
          "__isPolicy"
          "fn"
          "name"
        ];
        local = "to-host";
        included = "igloo";
        delivered = "tux";
        invalid = true;
      };
    };

    test-delivery-constructors = {
      expr =
        let
          route = policy.route {
            fromClass = "source";
            intoClass = "nixos";
            intoPath = [ "box" ];
          };
          deliver = policy.deliver {
            from = "source";
            to = "nixos";
            at = [ "box" ];
            mode = "nest";
          };
          source = {
            module.environment.etc.provided.text = "yes";
          };
        in
        {
          alias = route == deliver;
          pathSelectsMode =
            deliver == policy.deliver {
              from = "source";
              to = "nixos";
              at = [ "box" ];
            };
          invalidMode = fails (
            policy.deliver {
              from = "source";
              to = "nixos";
              mode = "unknown";
            }
          );
          invalidVerbatim = fails (
            policy.deliver {
              from = source;
              to = "nixos";
              mode = "verbatim";
            }
          );
          bothPaths = fails (
            policy.route {
              fromClass = "source";
              intoClass = "nixos";
              path = [ ];
              intoPath = [ ];
            }
          );
          provided =
            (policy.provide {
              class = "nixos";
              inherit (source) module;
            }).value.module.environment.etc.provided.text;
          pipelineOnly = (policy.pipelineOnly (_: { })).collisionPolicy;
        };
      expected = {
        alias = true;
        pathSelectsMode = true;
        invalidMode = true;
        invalidVerbatim = true;
        bothPaths = true;
        provided = "yes";
        pipelineOnly = "class-wins";
      };
    };

    test-built-in-policies = {
      expr =
        let
          ctx.system = "x86_64-linux";
        in
        {
          registered = builtins.attrNames plain.den.policies;
          conditional = builtins.filter (n: withParts.den.policies ? ${n}) partsNames;
          outputs = map (n: (builtins.head (fn outputsConfig n ctx)).value.path) routingNames;
          absentOutputs = map (n: fn config n ctx) routingNames;
          homePolicyNames = lib.mapAttrs (_: map (p: p.name)) plain.den.internal.channelPolicies;
          systems = map (e: e.value.system) (fn config "flake-to-systems" { });
          hosts = map (e: e.value.host.name or e.value.name) (fn config "system-to-os-outputs" ctx);
          homes = map (e: e.value.home.name or e.value.name) (fn config "system-to-hm-outputs" ctx);
          users = map (e: e.value.user.name) (
            fn config "host-to-users" { host = config.den.hosts.x86_64-linux.igloo; }
          );
          parts = (builtins.head (fn withParts "system-to-flake-parts" ctx)).value.flake-parts.name;
          partsRoute = (builtins.head (fn withParts "packages-to-flake-parts" { })).value.collectSubtree;
          osRoute = (builtins.head (fn plain "os-to-host" { host.class = "nixos"; })).value.intoClass;
          syntheticRoute = fn plain "os-to-host" { host.name = "synthetic"; };
          userRoute =
            (builtins.head (
              fn plain "user-to-host" {
                user.userName = "tux";
                host.class = "nixos";
              }
            )).value.path;
          wslOn =
            (builtins.head (
              fn plain "host-to-wsl-host" {
                host = {
                  class = "nixos";
                  name = "igloo";
                  wsl.enable = true;
                };
              }
            )).__targetKind;
          wslRoute =
            (builtins.head (
              fn plain "wsl-to-host" {
                host = {
                  class = "nixos";
                  wsl.enable = true;
                };
              }
            )).value.path;
          wslOff = fn plain "host-to-wsl-host" {
            host = {
              class = "nixos";
              wsl.enable = false;
            };
          };
        };
      expected = {
        registered = lib.sort builtins.lessThan stockNames;
        conditional = partsNames;
        outputs = map (n: [
          "flake"
          (lib.removeSuffix "-to-flake" n)
          "x86_64-linux"
        ]) routingNames;
        systems = [ "x86_64-linux" ];
        hosts = [
          "igloo"
          "igloo"
        ];
        homes = [
          "tux"
          "tux"
        ];
        users = [ "tux" ];
        parts = "flake-parts-x86_64-linux";
        partsRoute = true;
        osRoute = "nixos";
        syntheticRoute = [ ];
        userRoute = [
          "users"
          "users"
          "tux"
        ];
        wslOn = "wsl-host";
        wslRoute = [ "wsl" ];
        wslOff = [ ];
        absentOutputs = map (_: [ ]) routingNames;
        homePolicyNames = lib.genAttrs [ "homeManager" "hjem" "maid" ] (
          class:
          let
            name = if class == "homeManager" then "hm" else class;
          in
          [
            "host-to-${name}-users"
            "host-to-${name}-schema-includes"
            "${name}-user-detect"
            "${name}-os-user-class-fwd-host"
          ]
        );
      };
    };

    test-when-keeps-target-on-policy-function = {
      expr =
        let
          target = config.den.hosts.x86_64-linux.igloo;
          deliver = policy.include.atClass "nixos" target { nixos = { }; };
          direct = policy.when (_: true) deliver;
          wrapped = policy.when (_: true) (_: [ deliver ]);
          effect = builtins.head (wrapped.fn { });
        in
        {
          local = direct.meta ? guard && !(direct ? __at) && !(direct ? __atClass);
          class = effect.__atClass;
          receivingHost = effect.__at.name;
          inactive = (policy.when (_: false) (_: [ deliver ])).fn { };
        };
      expected = {
        local = true;
        class = "nixos";
        receivingHost = "igloo";
        inactive = [ ];
      };
    };

    test-pipe-surface = {
      expr = {
        stages = builtins.attrNames policy.pipe;
        inherit ((policy.pipe.from { name = "items"; } [ policy.pipe.withProvenance ]).value) pipeName;
      };
      expected = {
        stages = [
          "append"
          "as"
          "broadcast"
          "collect"
          "collectAll"
          "expose"
          "filter"
          "fold"
          "for"
          "from"
          "to"
          "transform"
          "withProvenance"
        ];
        pipeName = "items";
      };
    };
  };
}
