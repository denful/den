# Examples from docs/src/content/docs/reference/aspects.mdx.
{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  osConfig = config: name: config.flake.nixosConfigurations.${name}.config;
  defaults.den.default.nixos.system.stateVersion = "25.11";
  localHost.den.hosts.x86_64-linux.igloo = { };
  guarded =
    includeGit:
    let
      config = evaluate [
        defaults
        localHost
        (
          { den, ... }:
          {
            den.aspects.git.nixos.environment.etc.git-present.text = "yes";
            den.aspects.igloo.includes = [
              (den.lib.policy.when ({ host, ... }: host.hasAspect den.aspects.git) {
                nixos.environment.variables.GIT_ENABLED = "true";
              })
            ]
            ++ lib.optional includeGit den.aspects.git;
          }
        )
      ];
    in
    (osConfig config "igloo").environment.variables ? GIT_ENABLED;
  collision =
    aspectPolicy: hostPolicy:
    let
      config = evaluate [
        defaults
        localHost
        {
          den.config.classModuleCollisionPolicy = "error";
          den.schema.host.collisionPolicy = lib.mkDefault "den-wins";
          den.aspects.igloo.nixos._module.args.host = "module-host";
          den.aspects.probe = {
            meta.collisionPolicy = aspectPolicy;
            nixos =
              { host, config, ... }:
              {
                networking.hostName = if builtins.isString host then host else host.name;
              };
          };
        }
        (lib.optionalAttrs (hostPolicy != null) {
          den.hosts.x86_64-linux.igloo.collisionPolicy = hostPolicy;
        })
        (
          { den, ... }:
          {
            den.aspects.igloo.includes = [ den.aspects.probe ];
          }
        )
      ];
    in
    (osConfig config "igloo").networking.hostName;
in
{
  flake.tests.docs-aspects = {
    # A nested aspect has meta.name (always its key, even over a written one)
    # and meta.aspect-chain, static or parametric (read without calling it),
    # and no `name` unless written; a written name and other own meta keys are
    # kept. It also has provides and _; the table's other structural keys
    # appear only when written.
    test-nested-aspect-name-and-meta =
      let
        den =
          (evaluate [
            (
              { lib, ... }:
              {
                den.aspects.foo.bar = { };
                den.aspects.a.b.c = { };
                den.aspects.foo.fn = { host, ... }: { };
                den.aspects.a.b.fn = { host, ... }: { };
                den.aspects.mine.child = {
                  name = "custom";
                  meta.name = "custom-meta";
                  meta.tag = "mine";
                };
                den.aspects.foo.withIncludes.includes = [ ];
                den.aspects.mine.tagged.meta.tag = "t";
              }
            )
          ]).den;
        idOf = a: {
          hasName = a ? name;
          metaName = a.meta.name;
          inherit (a.meta) aspect-chain;
        };
      in
      {
        expr = {
          static = idOf den.aspects.foo.bar;
          staticDeep = idOf den.aspects.a.b.c;
          parametric = idOf den.aspects.foo.fn;
          parametricDeep = idOf den.aspects.a.b.fn;
          own = idOf den.aspects.mine.child // {
            inherit (den.aspects.mine.child) name;
            inherit (den.aspects.mine.child.meta) tag;
          };
          # Other meta keys you write are kept beside the derived ones.
          ownMetaOnly = idOf den.aspects.mine.tagged // {
            inherit (den.aspects.mine.tagged.meta) tag;
          };
          includesOnlyWhenWritten = {
            unwritten = den.aspects.foo.bar ? includes;
            written = den.aspects.foo.withIncludes ? includes;
          };
          keys = lib.genAttrs [ "static" "parametric" ] (
            kind:
            let
              a = if kind == "static" then den.aspects.foo.bar else den.aspects.foo.fn;
            in
            lib.genAttrs [
              "provides"
              "_"
              "includes"
              "excludes"
              "policies"
              "admits"
              "policyEnforcement"
              "classes"
              "description"
            ] (k: a ? ${k})
          );
        };
        expected = {
          static = {
            hasName = false;
            metaName = "bar";
            aspect-chain = [ "foo" ];
          };
          staticDeep = {
            hasName = false;
            metaName = "c";
            aspect-chain = [
              "a"
              "b"
            ];
          };
          parametric = {
            hasName = false;
            metaName = "fn";
            aspect-chain = [ "foo" ];
          };
          parametricDeep = {
            hasName = false;
            metaName = "fn";
            aspect-chain = [
              "a"
              "b"
            ];
          };
          own = {
            hasName = true;
            name = "custom";
            metaName = "child";
            aspect-chain = [ "mine" ];
            tag = "mine";
          };
          ownMetaOnly = {
            hasName = false;
            metaName = "tagged";
            aspect-chain = [ "mine" ];
            tag = "t";
          };
          includesOnlyWhenWritten = {
            unwritten = false;
            written = true;
          };
          # provides and _ are always there; the rest only when written.
          keys = lib.genAttrs [ "static" "parametric" ] (
            _:
            {
              provides = true;
              _ = true;
            }
            // lib.genAttrs [
              "includes"
              "excludes"
              "policies"
              "admits"
              "policyEnforcement"
              "classes"
              "description"
            ] (_: false)
          );
        };
      };

    test-generated-stubs =
      let
        config = evaluate [
          {
            den.hosts.x86_64-linux.igloo.users.tux.classes = [
              "user"
              "homeManager"
            ];
            den.homes.x86_64-linux.pingu = { };
            den.users.unplaced.shell = "fish";
          }
        ];
        inherit (config.den) aspects;
      in
      {
        expr = {
          host = aspects.igloo ? nixos;
          home = aspects.pingu ? homeManager;
          user = aspects.tux ? user && aspects.tux ? homeManager;
          registryOnly = aspects ? unplaced;
        };
        expected = {
          host = true;
          home = true;
          user = true;
          registryOnly = false;
        };
      };

    test-candidate-lookup =
      let
        config = evaluate [
          defaults
          (
            { den, ... }:
            {
              den.default.homeManager.home.stateVersion = "25.11";
              den.default.includes = [ den.batteries.define-user ];
              den.hosts.x86_64-linux.igloo.users.tux.classes = [ "homeManager" ];
              den.homes.x86_64-linux.tux = { };
              den.homes.x86_64-linux."tux@igloo" = { };
              den.aspects.tux.homeManager.home.sessionVariables.BARE = "yes";
              den.aspects."tux@igloo".homeManager.home.sessionVariables.QUALIFIED = "yes";
              den.aspects.igloo.tux.homeManager.home.sessionVariables.NESTED = "yes";
            }
          )
        ];
        markers =
          home:
          builtins.attrNames (
            builtins.intersectAttrs {
              BARE = null;
              QUALIFIED = null;
              NESTED = null;
            } home.home.sessionVariables
          );
      in
      {
        expr = {
          user = markers (osConfig config "igloo").home-manager.users.tux;
          boundHome = markers config.flake.homeConfigurations."tux@igloo".config;
          plainHome = markers config.flake.homeConfigurations.tux.config;
        };
        expected = {
          user = [
            "BARE"
            "NESTED"
            "QUALIFIED"
          ];
          boundHome = [
            "BARE"
            "QUALIFIED"
          ];
          plainHome = [ "BARE" ];
        };
      };

    test-exported-namespace =
      let
        config = evaluate [
          (inputs.den.namespace "demo" true)
          (inputs.den.namespace "local" false)
          {
            den.ful.demo.sample.nixos.environment.etc.demo.text = "yes";
            den.ful.local.sample.nixos.environment.etc.local.text = "yes";
          }
        ];
      in
      {
        expr = {
          exported = builtins.attrNames config.flake.denful;
          localAvailable = config.local ? sample;
          alias = config.demo ? sample;
        };
        expected = {
          exported = [ "demo" ];
          localAvailable = true;
          alias = true;
        };
      };

    test-default-aspect =
      let
        config = evaluate [
          defaults
          localHost
          {
            den.schema.sample.isEntity = true;
            den.default.nixos.environment.etc.shared.text = "yes";
          }
        ];
      in
      {
        expr = {
          host = (osConfig config "igloo").environment.etc.shared.text;
          customIncludes = config.den.schema.sample.includes;
        };
        expected = {
          host = "yes";
          customIncludes = [ ];
        };
      };

    test-reserved-keys-and-meta =
      let
        config = evaluate [
          defaults
          localHost
          {
            den.reservedKeys = [
              "settings"
              "tags"
            ];
            den.aspects.igloo.settings.nixos.environment.etc.reserved.text = "no";
            den.aspects.igloo.provides.child.nixos.environment.etc.child.text = "no";
            den.aspects.igloo.meta.provider = [ "old spelling" ];
          }
        ];
        aspect = config.den.aspects.igloo;
      in
      {
        expr = {
          collectedChildren = builtins.length ((aspect._.__functor aspect._ { }).includes);
          reservedLanded = (osConfig config "igloo").environment.etc ? reserved;
          chain = aspect.meta.aspect-chain;
          childChain = aspect.provides.child.meta.aspect-chain;
          inherit (aspect.admits) default allow deny;
          inherit (aspect) policyEnforcement;
        };
        expected = {
          collectedChildren = 0;
          reservedLanded = false;
          chain = [ ];
          childChain = [ "igloo" ];
          default = null;
          allow = [ ];
          deny = [ ];
          policyEnforcement = null;
        };
      };

    test-conditional-aspect = {
      expr = [
        (guarded true)
        (guarded false)
      ];
      expected = [
        true
        false
      ];
    };

    test-collision-policy = {
      expr = [
        (collision "den-wins" "class-wins")
        (collision null "class-wins")
        (collision null null)
      ];
      expected = [
        "igloo"
        "module-host"
        "igloo"
      ];
    };

    test-direct-child-collection =
      let
        target =
          alias:
          osConfig (evaluate [
            defaults
            localHost
            (
              { den, ... }:
              {
                den.aspects.source = {
                  direct = {
                    nixos.environment.etc.aspect-direct.text = "direct";
                    deeper.nixos.environment.etc.aspect-deeper.text = "deeper";
                  };
                  provides.explicit.nixos.environment.etc.aspect-explicit.text = "provides";
                  _.legacy.nixos.environment.etc.aspect-legacy.text = "underscore";
                };
                den.aspects.igloo.includes = [ den.aspects.source.${alias} ];
              }
            )
          ]) "igloo";
        markers =
          alias:
          builtins.filter (lib.hasPrefix "aspect-") (builtins.attrNames (target alias).environment.etc);
      in
      {
        expr = map markers [
          "_"
          "provides"
        ];
        expected = [
          [ "aspect-direct" ]
          [ "aspect-direct" ]
        ];
      };

    test-special-args-collision =
      let
        inherit ((evaluate [ ]).den.lib.aspects.fx.aspect) wrapClassModule;
        evaluatePolicy =
          globalPolicy:
          let
            wrapped = wrapClassModule {
              inherit globalPolicy;
              aspectPolicy = null;
              ctx.host = "from-den";
              module =
                { host, config, ... }:
                {
                  value = host;
                };
            };
            result = lib.evalModules {
              specialArgs.host = "from-special-args";
              modules = [
                {
                  options = {
                    value = lib.mkOption { type = lib.types.str; };
                    warnings = lib.mkOption {
                      type = lib.types.listOf lib.types.str;
                      default = [ ];
                    };
                  };
                }
                wrapped.module
                (lib.setFunctionArgs wrapped.validator wrapped.validatorAdvertisedArgs)
              ];
            };
          in
          {
            inherit (result.config) value warnings;
          };
      in
      {
        expr = map evaluatePolicy [
          "error"
          "den-wins"
          "class-wins"
        ];
        expected = [
          {
            value = "from-den";
            warnings = [ ];
          }
          {
            value = "from-den";
            warnings = [ ];
          }
          {
            value = "from-special-args";
            warnings = [ ];
          }
        ];
      };

    test-forward-resolved-source =
      let
        config = evaluate [
          defaults
          localHost
          (
            { den, ... }:
            {
              den.hosts.x86_64-linux.iceberg = { };
              den.classes.ssh-host-key.description = "Keys for another host";
              den.aspects.igloo.ssh-host-key.environment.etc.forwarded.text = "igloo";
              den.aspects.iceberg.includes = [
                (
                  { host }:
                  den.batteries.forward {
                    each = lib.filter (h: h.name != host.name) (lib.attrValues den.hosts.${host.system});
                    fromClass = _: "ssh-host-key";
                    intoClass = _: host.class;
                    intoPath = _: [ ];
                  }
                )
              ];
            }
          )
        ];
      in
      {
        expr = {
          target = (osConfig config "iceberg").environment.etc.forwarded.text;
          source = (osConfig config "igloo").environment.etc ? forwarded;
        };
        expected = {
          target = "igloo";
          source = false;
        };
      };
  };
}
