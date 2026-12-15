# Backs docs/src/content/docs/explanation/scope-partitioning.mdx. Cells evaluate on
# den's real defaults (plain evalModules) with the page's printed fleet.
{ inputs, lib, ... }:
let
  cfg =
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        {
          den.default.nixos.system.stateVersion = "25.11";
          den.hosts.x86_64-linux.igloo.users = {
            tux = { };
            pingu = { };
          };
          den.hosts.x86_64-linux.server.users.admin = { };
        }
      ];
    }).config;
  inherit (cfg) den;
  fxLib = den.lib.aspects.fx;
  flakeState = (den.lib.aspects.resolveWithState "nixos" (den.lib.resolveEntity "flake" { })).state;
  hostRoot = den.lib.resolveEntity "host" { host = den.hosts.x86_64-linux.igloo; };
  hostState =
    (fxLib.pipeline.fxFullResolve {
      class = "nixos";
      ctx = fxLib.aspect.ctxFromHandlers (hostRoot.__scopeHandlers or { });
      self = den.lib.aspects.normalizeRoot hostRoot;
    }).state;
in
{
  flake.tests.docs-scope-partitioning = {
    test-scope-ids = {
      expr = map fxLib.pipeline.mkScopeId [
        {
          host.name = "igloo";
          user.name = "tux";
        }
        { priority = 5; }
        {
          order = [ 1 ];
          host.name = "igloo";
        }
        { }
      ];
      expected = [
        "host=igloo,user=tux"
        "priority=5"
        "host=igloo"
        ""
      ];
    };

    test-flake-scope-tree = {
      expr = flakeState.scopeParent null;
      expected = {
        "system=x86_64-linux" = "";
        "host=igloo,system=x86_64-linux" = "system=x86_64-linux";
        "host=igloo,system=x86_64-linux,user=tux" = "host=igloo,system=x86_64-linux";
        "host=igloo,system=x86_64-linux,user=pingu" = "host=igloo,system=x86_64-linux";
        "host=server,system=x86_64-linux" = "system=x86_64-linux";
        "host=server,system=x86_64-linux,user=admin" = "host=server,system=x86_64-linux";
      };
    };

    test-host-rooted-tree = {
      expr = {
        root = hostState.rootScopeId;
        parent = hostState.scopeParent null;
      };
      expected = {
        root = "host=igloo";
        parent = {
          "host=igloo,user=tux" = "host=igloo";
          "host=igloo,user=pingu" = "host=igloo";
        };
      };
    };

    test-state-fields = {
      expr = builtins.all (k: hostState ? ${k}) [
        "scopedClassImports"
        "scopedAspectPolicies"
        "scopedDeferredIncludes"
        "scopedIncludesChain"
        "scopedConstraintRegistry"
        "scopedRoutes"
        "scopedInstantiates"
        "scopedProvides"
        "scopedPipeEffects"
        "seen"
        "includeSeen"
        "pathSetByScope"
        "currentScope"
        "rootScopeId"
        "scopeParent"
        "scopeContexts"
      ];
      expected = true;
    };

    test-include-dedup-keys-scoped = {
      expr =
        let
          scopes = builtins.attrNames (hostState.scopeContexts null);
          keys = builtins.attrNames (hostState.includeSeen null);
        in
        builtins.all (k: builtins.any (s: lib.hasPrefix "${s}/" k) scopes) keys && keys != [ ];
      expected = true;
    };

    # A provide registered at flake-system scope does not deliver into hosts.
    test-flake-system-provide-stays = {
      expr =
        map
          (
            kind:
            let
              c =
                (lib.evalModules {
                  specialArgs = { inherit inputs; };
                  modules = [
                    inputs.den.flakeModule
                    (
                      { den, ... }:
                      {
                        den.default.nixos.system.stateVersion = "25.11";
                        den.hosts.x86_64-linux.igloo = { };
                        den.schema.${if kind == "host-arg" then "flake-system" else kind}.includes = [
                          (den.lib.policy.mkPolicy "probe-provide" (
                            if kind == "host-arg" then ({ host, ... }: probe) else (_: probe)
                          ))
                        ];
                      }
                    )
                  ];
                }).config;
              probe = [
                (den.lib.policy.provide {
                  class = "nixos";
                  module.environment.etc.provided.text = kind;
                })
              ];
            in
            c.flake.nixosConfigurations.igloo.config.environment.etc ? provided
          )
          [
            "flake-system"
            "host"
            "host-arg"
          ];
      expected = [
        false
        true
        true
      ];
    };

    # Only named aspects carry a dedup key; identical anonymous ones each apply.
    test-include-dedup-named-only = {
      expr =
        let
          c =
            (lib.evalModules {
              specialArgs = { inherit inputs; };
              modules = [
                inputs.den.flakeModule
                (
                  { den, lib, ... }:
                  {
                    den.default.nixos.system.stateVersion = "25.11";
                    den.hosts.x86_64-linux.igloo = { };
                    den.aspects.marks-option.nixos.options.marks = lib.mkOption {
                      type = lib.types.listOf lib.types.str;
                      default = [ ];
                    };
                    den.aspects.named.nixos.marks = [ "named" ];
                    den.aspects.igloo.includes = [
                      den.aspects.marks-option
                      den.aspects.named
                      den.aspects.named
                      { nixos.marks = [ "anon" ]; }
                      { nixos.marks = [ "anon" ]; }
                    ];
                  }
                )
              ];
            }).config;
        in
        lib.sort (a: b: a < b) c.flake.nixosConfigurations.igloo.config.marks;
      expected = [
        "anon"
        "anon"
        "named"
      ];
    };
  };
}
