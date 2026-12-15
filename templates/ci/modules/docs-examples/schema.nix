# Examples and option checks for docs/src/content/docs/reference/schema.mdx.
{
  denTest,
  inputs,
  lib,
  ...
}:
{
  flake.tests.docs-schema = {
    # Schema Base Modules: den.schema.{conf,host,user,aspect} declare shared metadata and defaults,
    # and den.schema.conf supplies instance-level includes and excludes on host, user, and home.
    # Uses plain evalModules so denTest's mkDefault [ "homeManager" ] does not double-list classes.
    test-schema-base-modules =
      let
        eval = lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            (
              { den, ... }:
              let
                kept = {
                  name = "kept";
                  nixos.environment.etc.from-host-include.text = "yes";
                };
                blocked = {
                  name = "blocked";
                  nixos.environment.etc.from-host-exclude.text = "no";
                };
              in
              {
                den.default.nixos.system.stateVersion = lib.mkDefault "25.11";
                den.schema.conf =
                  { lib, ... }:
                  {
                    options.team = lib.mkOption {
                      type = lib.types.str;
                      default = "core";
                    };
                  };

                den.schema.host =
                  { lib, ... }:
                  {
                    options.hardened = lib.mkEnableOption "Is it secure";
                    config.hardened = lib.mkDefault true;
                  };

                den.schema.user =
                  { lib, ... }:
                  {
                    config.classes = lib.mkDefault [ "homeManager" ];
                  };

                den.schema.aspect =
                  { lib, ... }:
                  {
                    options.owner = lib.mkOption {
                      type = lib.types.str;
                      default = "platform";
                    };
                  };

                den.aspects.igloo.includes = [ blocked ];
                den.hosts.x86_64-linux.igloo = {
                  users.alice = { };
                  users.bob = { };
                  includes = [ kept ];
                  excludes = [ blocked ];
                };
                den.homes.x86_64-linux.vic = { };
              }
            )
          ];
        };
        inherit (eval.config) den flake;
      in
      {
        expr = {
          iglooHardened = den.hosts.x86_64-linux.igloo.hardened;
          iglooTeam = den.hosts.x86_64-linux.igloo.team;
          aliceClasses = den.hosts.x86_64-linux.igloo.users.alice.classes;
          aliceTeam = den.hosts.x86_64-linux.igloo.users.alice.team;
          vicTeam = den.homes.x86_64-linux.vic.team;
          aspectOwner = den.aspects.igloo.owner;
          hostIncludeLanded = flake.nixosConfigurations.igloo.config.environment.etc.from-host-include.text;
          hostExcludeBlocked = flake.nixosConfigurations.igloo.config.environment.etc ? from-host-exclude;
        };
        expected = {
          iglooHardened = true;
          iglooTeam = "core";
          aliceClasses = [ "homeManager" ];
          aliceTeam = "core";
          vicTeam = "core";
          aspectOwner = "platform";
          hostIncludeLanded = "yes";
          hostExcludeBlocked = false;
        };
      };

    # Per-kind strict mode: isStrict is set per kind (or all five via flakeModules.strict),
    # not centralized on den.schema.aspect. Also checks that den.schema.aspect.isStrict = true
    # leaves den.hosts open while den.schema.host.isStrict = true closes den.hosts.
    test-per-kind-strict-mode =
      let
        perKind = lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            (
              { den, ... }:
              {
                den.schema.host.isStrict = true;
                den.schema.user = den.lib.strict;
              }
            )
          ];
        };
        aspectOnlyStrict = lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            (
              { den, ... }:
              {
                den.schema.aspect = den.lib.strict;
                den.hosts.x86_64-linux.igloo.customFreeform = "allowed";
              }
            )
          ];
        };
        hostStrictRejects = lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            (
              { den, ... }:
              {
                den.schema.host.isStrict = true;
                den.hosts.x86_64-linux.igloo.customFreeform = "rejected";
              }
            )
          ];
        };
        allFive = lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            inputs.den.flakeModules.strict
          ];
        };
      in
      {
        expr = {
          perKind = {
            host = perKind.config.den.schema.host.isStrict;
            user = perKind.config.den.schema.user.isStrict;
            home = perKind.config.den.schema.home.isStrict;
            aspect = perKind.config.den.schema.aspect.isStrict or false;
            flake = perKind.config.den.schema.flake.isStrict;
          };
          aspectStrictKeepsHostOpen =
            aspectOnlyStrict.config.den.hosts.x86_64-linux.igloo.customFreeform == "allowed";
          hostStrictThrows =
            !(builtins.tryEval hostStrictRejects.config.den.hosts.x86_64-linux.igloo.customFreeform).success;
          allFive = {
            host = allFive.config.den.schema.host.isStrict;
            user = allFive.config.den.schema.user.isStrict;
            home = allFive.config.den.schema.home.isStrict;
            aspect = allFive.config.den.schema.aspect.isStrict;
            flake = allFive.config.den.schema.flake.isStrict;
          };
        };
        expected = {
          perKind = {
            host = true;
            user = true;
            home = false;
            aspect = false;
            flake = false;
          };
          aspectStrictKeepsHostOpen = true;
          hostStrictThrows = true;
          allFive = {
            host = true;
            user = true;
            home = true;
            aspect = true;
            flake = true;
          };
        };
      };

    # den.schema.<kind>.admits and policyEnforcement merging across layers,
    # plus element type check on den.schema.<kind>.includes.
    test-schema-admits-and-enforcement = denTest (
      { den, ... }:
      let
        trustedPolicy = {
          __isPolicy = true;
          name = "trusted";
          fn = _: [ ];
        };
        blockedPolicy = {
          __isPolicy = true;
          name = "blocked";
          fn = _: [ ];
        };
        badIncludeEval = lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            { den.schema.host.includes = [ "not-an-aspect" ]; }
          ];
        };
      in
      {
        imports = [
          {
            den.schema.host = {
              admits = {
                default = "deny";
                allow = [ trustedPolicy ];
                deny = [ blockedPolicy ];
              };
              policyEnforcement = "lenient";
            };
          }
          {
            den.schema.host = {
              admits.default = null;
              policyEnforcement = "strict";
            };
          }
        ];

        expr = {
          admitsDefault = den.schema.host.admits.default;
          allowLen = builtins.length den.schema.host.admits.allow;
          denyLen = builtins.length den.schema.host.admits.deny;
          enforcement = den.schema.host.policyEnforcement;
          badIncludeThrows =
            !(builtins.tryEval (
              builtins.all (x: builtins.seq x true) badIncludeEval.config.den.schema.host.includes
            )).success;
        };
        expected = {
          admitsDefault = "deny";
          allowLen = 1;
          denyLen = 1;
          enforcement = "strict";
          badIncludeThrows = true;
        };
      }
    );

    # den.hosts flat form + defaults, wsl defaults, external instantiate throw,
    # home-manager.enable = false behavior vs user-detect, and user.aspect 3-way composition.
    test-hosts-flat-and-user-aspect = denTest (
      { den, config, ... }:
      let
        missingSystemEval = lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            { den.hosts.nosys = { }; }
          ];
        };
      in
      {
        den.hosts.myhost = {
          system = "x86_64-linux";
          users.vic = { };
        };
        den.hosts.x86_64-linux.remote.class = "external";
        den.hosts.x86_64-linux.hmOff = {
          home-manager.enable = false;
          users.vic.classes = [ "homeManager" ];
        };

        den.aspects.vic.homeManager.home.sessionVariables.FROM_BARE = "1";
        den.aspects."vic@myhost".homeManager.home.sessionVariables.FROM_QUAL = "1";
        den.aspects.myhost.vic.homeManager.home.sessionVariables.FROM_NESTED = "1";

        expr =
          let
            h = den.hosts.x86_64-linux.myhost;
            hmVars =
              config.flake.nixosConfigurations.myhost.config.home-manager.users.vic.home.sessionVariables;
          in
          {
            inherit (h)
              name
              hostName
              system
              class
              description
              intoAttr
              ;
            wslEnable = h.wsl.enable;
            wslModuleHasImports = h.wsl.module ? imports;
            externalIntoAttr = den.hosts.x86_64-linux.remote.intoAttr;
            externalInstantiateThrows =
              !(builtins.tryEval (den.hosts.x86_64-linux.remote.instantiate { })).success;
            missingSystemThrows = !(builtins.tryEval missingSystemEval.config.den.hosts).success;
            # Setting home-manager.enable = false disables host-to-hm-users, while hm-user-detect
            # at user scope still activates for users with "homeManager" in classes.
            hmOffStillHasHm = config.flake.nixosConfigurations.hmOff.config ? home-manager;
            hmVars = lib.getAttrs [
              "FROM_BARE"
              "FROM_QUAL"
              "FROM_NESTED"
            ] hmVars;
          };
        expected = {
          name = "myhost";
          hostName = "myhost";
          system = "x86_64-linux";
          class = "nixos";
          description = "nixos.myhost@x86_64-linux";
          intoAttr = [
            "nixosConfigurations"
            "myhost"
          ];
          wslEnable = false;
          wslModuleHasImports = true;
          externalIntoAttr = [ ];
          externalInstantiateThrows = true;
          missingSystemThrows = true;
          hmOffStillHasHm = true;
          hmVars = {
            FROM_BARE = "1";
            FROM_QUAL = "1";
            FROM_NESTED = "1";
          };
        };
      }
    );

    # den.users, den.predicates, den.users.<name>.hosts, anonymous-predicates.suppressWarnings,
    # and error checks (unknown host name, reading host.users inside predicate).
    test-users-registry-and-predicates = denTest (
      { den, ... }:
      let
        unknownHostEval = lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            {
              den.users.ghost.hosts = [ "nonexistent" ];
              den.hosts.x86_64-linux.box = { };
            }
          ];
        };
        cyclicPredEval = lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            {
              den.migrations.anonymous-predicates.suppressWarnings = true;
              den.users.ghost.hosts = [ ({ host, ... }: host.users ? ghost) ];
              den.hosts.x86_64-linux.box = { };
            }
          ];
        };
      in
      {
        den.migrations.anonymous-predicates.suppressWarnings = true;
        den.predicates.isProd = { host, ... }: (host.environment or null) == "prod";

        den.users.alice = {
          shell = lib.mkDefault "zsh";
          hosts = [ (den.lib.cond.predicate "isProd") ];
        };
        den.users.bob = {
          hosts = [ ({ host, ... }: host.name == "devbox") ];
        };

        den.hosts.x86_64-linux.prodbox = {
          environment = "prod";
          users.localOnly = { };
        };
        den.hosts.x86_64-linux.devbox.environment = "dev";

        expr = {
          registryKeys = builtins.sort (a: b: a < b) (builtins.attrNames den.users);
          prodUsers = builtins.sort (a: b: a < b) (builtins.attrNames den.hosts.x86_64-linux.prodbox.users);
          devUsers = builtins.attrNames den.hosts.x86_64-linux.devbox.users;
          aliceShell = den.hosts.x86_64-linux.prodbox.users.alice.shell;
          unknownHostThrows =
            !(builtins.tryEval (builtins.attrNames unknownHostEval.config.den.hosts.x86_64-linux.box.users))
            .success;
          cyclicPredThrows =
            !(builtins.tryEval (builtins.attrNames cyclicPredEval.config.den.hosts.x86_64-linux.box.users))
            .success;
        };
        expected = {
          registryKeys = [
            "alice"
            "bob"
          ];
          prodUsers = [
            "alice"
            "localOnly"
          ];
          devUsers = [ "bob" ];
          aliceShell = "zsh";
          unknownHostThrows = true;
          cyclicPredThrows = true;
        };
      }
    );

    # den.migrations.user-host-content.acknowledged turns off user-aspects/mutual-provider
    # transition defaults on every host (plain evalModules so transitionDefaults stays true);
    # explicit den.batteries.user-aspects still delivers when acknowledged = true.
    test-migrations-user-host-content-acknowledged =
      let
        evalWith =
          acknowledged: explicitUserAspects:
          lib.evalModules {
            specialArgs = { inherit inputs; };
            modules = [
              inputs.den.flakeModule
              (
                { den, ... }:
                {
                  den.migrations.user-host-content.acknowledged = acknowledged;
                  den.default.nixos.system.stateVersion = lib.mkDefault "25.11";
                  den.hosts.x86_64-linux.igloo.users.tux = { };
                  den.aspects.igloo.includes = lib.optional explicitUserAspects den.batteries.user-aspects;
                  den.aspects.tux.nixos.environment.etc.from-user.text = "hi";
                }
              )
            ];
          };
      in
      {
        expr = {
          unacknowledgedLands =
            (evalWith false false).config.flake.nixosConfigurations.igloo.config.environment.etc ? from-user;
          acknowledgedBlocked =
            (evalWith true false).config.flake.nixosConfigurations.igloo.config.environment.etc ? from-user;
          acknowledgedWithExplicitLands =
            (evalWith true true).config.flake.nixosConfigurations.igloo.config.environment.etc ? from-user;
        };
        expected = {
          unacknowledgedLands = true;
          acknowledgedBlocked = false;
          acknowledgedWithExplicitLands = true;
        };
      };

    # den.homes: flat form, plain/synthetic/declared/external-host bindings, osConfig wrapper,
    # read-only home.host throw, and @system published output keys.
    test-homes-bindings-and-outputs = denTest (
      { den, config, ... }:
      let
        setHostEval = lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            {
              den.homes.x86_64-linux.vic.host = {
                name = "override";
              };
            }
          ];
        };
      in
      {
        den.default.includes = [ den.batteries.define-user ];
        den.hosts.x86_64-linux.igloo.users.tux.shell = "fish";
        den.hosts.x86_64-linux.ext.class = "external";
        den.aspects.igloo.includes = [ den.batteries.hostname ];
        den.users.vic.shell = "zsh";

        den.homes.x86_64-linux.vic = { };
        den.homes."tux@igloo".system = "x86_64-linux";
        den.homes.x86_64-linux."vic@remote" = { };
        den.homes.x86_64-linux."vic@ext" = { };
        den.homes.x86_64-linux.alice = { };
        den.homes.aarch64-darwin.alice = { };

        den.aspects.tux.homeManager =
          {
            osConfig ? null,
            ...
          }:
          {
            home.sessionVariables.OS_HOST = if osConfig == null then "none" else osConfig.networking.hostName;
          };
        den.aspects.vic.homeManager =
          {
            osConfig ? "absent",
            ...
          }:
          {
            home.sessionVariables.OS_STATE =
              if osConfig == "absent" then
                "absent"
              else if osConfig == null then
                "null"
              else
                osConfig.networking.hostName;
          };

        expr =
          let
            plain = den.homes.x86_64-linux.vic;
            synth = den.homes.x86_64-linux."vic@remote";
            extBound = den.homes.x86_64-linux."vic@ext";
            bound = den.homes.x86_64-linux."tux@igloo";
          in
          {
            publishedKeys = builtins.sort (a: b: a < b) (builtins.attrNames config.flake.homeConfigurations);
            setHostThrows = !(builtins.tryEval setHostEval.config.den.homes.x86_64-linux.vic.host).success;
            plain = {
              inherit (plain)
                name
                userName
                hostName
                host
                description
                ;
              userShell = plain.user.shell;
              osState = config.flake.homeConfigurations.vic.config.home.sessionVariables.OS_STATE;
            };
            synth = {
              inherit (synth)
                name
                userName
                hostName
                host
                ;
              userShell = synth.user.shell;
              osState = config.flake.homeConfigurations."vic@remote".config.home.sessionVariables.OS_STATE;
            };
            extBound = {
              hostClass = extBound.host.class;
              osState = config.flake.homeConfigurations."vic@ext".config.home.sessionVariables.OS_STATE;
            };
            bound = {
              inherit (bound)
                name
                userName
                hostName
                description
                ;
              hostIsIgloo = bound.host.name == "igloo" && bound.host.class == "nixos";
              userShell = bound.user.shell;
              osHost = config.flake.homeConfigurations."tux@igloo".config.home.sessionVariables.OS_HOST;
            };
          };
        expected = {
          publishedKeys = [
            "alice@aarch64-darwin"
            "alice@x86_64-linux"
            "tux@igloo"
            "vic"
            "vic@ext"
            "vic@remote"
          ];
          setHostThrows = true;
          plain = {
            name = "vic";
            userName = "vic";
            hostName = null;
            host = null;
            description = "home.vic@x86_64-linux";
            userShell = "zsh";
            osState = "absent";
          };
          synth = {
            name = "vic@remote";
            userName = "vic";
            hostName = "remote";
            host = {
              name = "remote";
              system = "x86_64-linux";
            };
            userShell = "zsh";
            osState = "absent";
          };
          extBound = {
            hostClass = "external";
            osState = "null";
          };
          bound = {
            name = "tux@igloo";
            userName = "tux";
            hostName = "igloo";
            description = "home.tux@x86_64-linux";
            hostIsIgloo = true;
            userShell = "fish";
            osHost = "igloo";
          };
        };
      }
    );

    # Entity resolved, hasAspect, and aspects introspection from den.schema.conf.
    test-entity-resolved-and-has-aspect = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.monitoring.nixos.services.prometheus.enable = true;
        den.aspects.igloo.includes = [ den.aspects.monitoring ];

        expr =
          let
            igloo = den.hosts.x86_64-linux.igloo;
          in
          {
            resolvedIsAttrs = builtins.isAttrs igloo.resolved;
            hasMonitoring = igloo.hasAspect den.aspects.monitoring;
            hasMonitoringInAspects = builtins.any (a: a.identity == "monitoring") igloo.aspects;
          };
        expected = {
          resolvedIsAttrs = true;
          hasMonitoring = true;
          hasMonitoringInAspects = true;
        };
      }
    );

    # Round-1 probes: isEntity computation, collisionPolicy as instance option (not schema attr),
    # admits explicit deny overriding built-in channel, and explicit policy route after acknowledgement.
    test-entity-kinds-and-collision-policy = denTest (
      { den, ... }:
      {
        den.schema.emptyKind = { };
        den.schema.collOnlyKind.includes = [ ];
        den.schema.declaredKind =
          { lib, ... }:
          {
            options.flag = lib.mkOption {
              type = lib.types.bool;
              default = false;
            };
          };
        den.schema.explicitKind.isEntity = true;

        den.schema.host.collisionPolicy = "class-wins";
        den.hosts.x86_64-linux.igloo.users.tux = { };

        expr = {
          emptyIsEntity = den.schema.emptyKind.isEntity;
          collOnlyIsEntity = den.schema.collOnlyKind.isEntity;
          declaredIsEntity = den.schema.declaredKind.isEntity;
          explicitIsEntity = den.schema.explicitKind.isEntity;
          schemaHasCollisionPolicy = den.schema.host ? collisionPolicy;
          hostInstanceCollisionPolicy = den.hosts.x86_64-linux.igloo.collisionPolicy;
        };
        expected = {
          emptyIsEntity = false;
          collOnlyIsEntity = false;
          declaredIsEntity = true;
          explicitIsEntity = true;
          schemaHasCollisionPolicy = false;
          hostInstanceCollisionPolicy = "class-wins";
        };
      }
    );

    test-admits-builtin-channel-and-explicit-deny =
      let
        evalWith =
          denyBuiltin:
          lib.evalModules {
            specialArgs = { inherit inputs; };
            modules = [
              inputs.den.flakeModule
              (
                { den, ... }:
                {
                  den.migrations.user-host-content.acknowledged = true;
                  den.default.nixos.system.stateVersion = lib.mkDefault "25.11";
                  den.schema.host.admits = {
                    default = "deny";
                    deny = lib.optional denyBuiltin den.policies.user-to-host;
                  };
                  den.hosts.x86_64-linux.igloo.users.tux = { };
                  den.aspects.tux.user.extraGroups = [ "wheel" ];
                }
              )
            ];
          };
      in
      {
        expr = {
          defaultDenyAllowsBuiltin =
            (evalWith false).config.flake.nixosConfigurations.igloo.config.users.users.tux.extraGroups;
          explicitDenyWithholdsBuiltin =
            (evalWith true).config.flake.nixosConfigurations.igloo.config.users.users.tux.extraGroups or [ ];
        };
        expected = {
          defaultDenyAllowsBuiltin = [ "wheel" ];
          explicitDenyWithholdsBuiltin = [ ];
        };
      };

    test-explicit-policy-route-after-acknowledgement =
      let
        eval = lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            (
              { den, ... }:
              {
                den.migrations.user-host-content.acknowledged = true;
                den.default.nixos.system.stateVersion = lib.mkDefault "25.11";
                den.classes.customHost.description = "explicitly routed class";
                den.policies.route-custom =
                  { host, user, ... }:
                  [
                    (den.lib.policy.route {
                      fromClass = "customHost";
                      intoClass = host.class;
                      receiver = host;
                    })
                  ];
                den.schema.user.includes = [ den.policies.route-custom ];
                den.hosts.x86_64-linux.igloo.users.tux = { };
                den.aspects.tux.customHost.environment.etc.routed.text = "delivered";
              }
            )
          ];
        };
      in
      {
        expr = eval.config.flake.nixosConfigurations.igloo.config.environment.etc.routed.text;
        expected = "delivered";
      };
  };
}
