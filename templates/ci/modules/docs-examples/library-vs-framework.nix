# Backed real-default tests for docs/src/content/docs/extending-den/library-or-framework.mdx.
# Uses the printed `terranixSchema` stand-in declaring `resource.aws_instance.{ami,tags}`.
{ inputs, lib, ... }:
let
  # Printed stand-in schema verbatim.
  terranixSchema = {
    options.resource.aws_instance = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options.ami = lib.mkOption {
            type = lib.types.str;
            default = "";
          };
          options.tags = lib.mkOption {
            type = lib.types.attrsOf lib.types.str;
            default = { };
          };
        }
      );
      default = { };
    };
  };

  evalTerranix =
    mod:
    (lib.evalModules {
      modules = [
        terranixSchema
        mod
      ];
    }).config.resource.aws_instance.web;

  # Printed Block 1 verbatim: pure inputs.den.lib + resolveEntity (no flakeModule or nixModule).
  pureLibBlock =
    let
      webServer = {
        terranix.resource.aws_instance.web.ami = "ami-0123";
        includes = [
          (
            { env, ... }:
            {
              terranix.resource.aws_instance.web.tags.Env = env;
            }
          )
        ];
      };

      denLib = inputs.den.lib {
        inherit lib;
        inputs = { };
        config.den = {
          lib = denLib;
          schema.terranix.includes = [ webServer ];
        };
      };

      prod = evalTerranix (
        denLib.aspects.resolve "terranix" (denLib.resolveEntity "terranix" { env = "prod"; })
      );
      noEnv = evalTerranix (denLib.aspects.resolve "terranix" (denLib.resolveEntity "terranix" { }));
    in
    {
      inherit prod noEnv;
    };

  # Printed Block 2 verbatim: inputs.den.nixModule without flakeModule.
  nixModuleBlock =
    let
      eval = lib.evalModules {
        modules = [
          (inputs.den.nixModule { })
          (
            { den, ... }:
            {
              den.aspects.web-server = {
                terranix.resource.aws_instance.web.ami = "ami-0123";
                includes = [
                  (
                    { env, ... }:
                    {
                      terranix.resource.aws_instance.web.tags.Env = env;
                    }
                  )
                ];
              };
            }
          )
        ];
      };

      inherit (eval.config) den;
      staging = evalTerranix (
        den.lib.aspects.resolve "terranix" (
          (den.lib.resolveEntity "terranix" { env = "staging"; })
          // {
            includes = [ den.aspects.web-server ];
          }
        )
      );
    in
    {
      inherit staging;
      denAttrs = builtins.attrNames den;
    };

  # Printed Block 3 verbatim: inputs.den.flakeModule combining OS and custom terranix class.
  flakeModuleBlock =
    { den, ... }:
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.classes.terranix.description = "Terranix infrastructure modules";

      den.hosts.x86_64-linux.igloo = { };

      den.aspects.web-server = {
        nixos.services.nginx.enable = true;
        terranix.resource.aws_instance.web.ami = "ami-0123";
        includes = [
          (
            { env, ... }:
            {
              terranix.resource.aws_instance.web.tags.Env = env;
            }
          )
        ];
      };

      den.aspects.igloo.includes = [ den.aspects.web-server ];
      den.schema.terranix.includes = [ den.aspects.web-server ];
    };
in
{
  flake.tests.docs-library-vs-framework = {
    # Block 1: pure inputs.den.lib resolves parametric includes with env and skips them without env.
    test-pure-lib-resolve-entity = {
      expr = pureLibBlock;
      expected = {
        prod = {
          ami = "ami-0123";
          tags.Env = "prod";
        };
        noEnv = {
          ami = "ami-0123";
          tags = { };
        };
      };
    };

    # Policy dispatch fires via resolveEntity; bare aspects skip policy dispatch but still apply
    # includes whose arguments are satisfiable (such as an optional parameter with default).
    test-pure-lib-policy-vs-bare-aspect =
      let
        webServer = {
          terranix.resource.aws_instance.web.ami = "ami-0123";
          includes = [
            (
              { env, ... }:
              {
                terranix.resource.aws_instance.web.tags.Env = env;
              }
            )
          ];
        };
        bareWithDefault = {
          terranix.resource.aws_instance.web.ami = "ami-0123";
          includes = [
            (
              {
                env ? "fallback",
                ...
              }:
              {
                terranix.resource.aws_instance.web.tags.Env = env;
              }
            )
          ];
        };
        denLib = inputs.den.lib {
          inherit lib;
          inputs = { };
          config.den = {
            lib = denLib;
            schema.terranix.includes = [
              (denLib.policy.mkPolicy "set-env" (_: [ (denLib.policy.resolve { env = "prod"; }) ]))
              webServer
            ];
          };
        };
        viaEntity = evalTerranix (denLib.aspects.resolve "terranix" (denLib.resolveEntity "terranix" { }));
        viaBareMissing = evalTerranix (
          denLib.aspects.resolve "terranix" {
            includes = [
              (denLib.policy.mkPolicy "set-env" (_: [ (denLib.policy.resolve { env = "prod"; }) ]))
              webServer
            ];
          }
        );
        viaBareDefault = evalTerranix (denLib.aspects.resolve "terranix" bareWithDefault);
      in
      {
        expr = {
          inherit viaEntity viaBareMissing viaBareDefault;
        };
        expected = {
          viaEntity = {
            ami = "ami-0123";
            tags.Env = "prod";
          };
          viaBareMissing = {
            ami = "ami-0123";
            tags = { };
          };
          viaBareDefault = {
            ami = "ami-0123";
            tags.Env = "fallback";
          };
        };
      };

    # Library-only limit with a class-bearing entity record under its own kind:
    # - with inputs.den.lib, setting migrations.user-host-content.acknowledged = true on config.den avoids reading den.batteries;
    # - with inputs.den.nixModule (which does not declare den.migrations), overriding `includes` on the resolveEntity record avoids it.
    test-pure-lib-class-bearing-entity-with-ack =
      let
        denLib = inputs.den.lib {
          inherit lib;
          inputs = { };
          config.den = {
            lib = denLib;
            migrations.user-host-content.acknowledged = true;
            schema.terranix.includes = [
              { terranix.resource.aws_instance.web.ami = "ami-0123"; }
            ];
          };
        };
        nixModEval = lib.evalModules {
          modules = [
            (inputs.den.nixModule { })
            {
              den.aspects.web.terranix.resource.aws_instance.web.ami = "ami-0123";
            }
          ];
        };
        inherit (nixModEval.config) den;
        classEntity = {
          terranix = {
            class = "terranix";
            name = "t";
          };
        };
      in
      {
        expr = {
          pureLib = evalTerranix (
            denLib.aspects.resolve "terranix" (denLib.resolveEntity "terranix" classEntity)
          );
          nixModule = evalTerranix (
            den.lib.aspects.resolve "terranix" (
              (den.lib.resolveEntity "terranix" classEntity)
              // {
                includes = [ den.aspects.web ];
              }
            )
          );
        };
        expected = {
          pureLib = {
            ami = "ami-0123";
            tags = { };
          };
          nixModule = {
            ami = "ami-0123";
            tags = { };
          };
        };
      };

    # Block 2: inputs.den.nixModule exposes only aspects, lib, policies (no hosts, homes, batteries).
    test-nix-module-layer = {
      expr = nixModuleBlock;
      expected = {
        denAttrs = [
          "aspects"
          "lib"
          "policies"
        ];
        staging = {
          ami = "ami-0123";
          tags.Env = "staging";
        };
      };
    };

    # Block 3: inputs.den.flakeModule combines NixOS host igloo and custom terranix class on one aspect.
    test-flake-module-mixed-domain =
      let
        cfg =
          (lib.evalModules {
            specialArgs = { inherit inputs; };
            modules = [
              inputs.den.flakeModule
              flakeModuleBlock
            ];
          }).config;
      in
      {
        expr = {
          nginx = cfg.flake.nixosConfigurations.igloo.config.services.nginx.enable;
          tfProd = evalTerranix (
            cfg.den.lib.aspects.resolve "terranix" (cfg.den.lib.resolveEntity "terranix" { env = "prod"; })
          );
          tfNoEnv = evalTerranix (
            cfg.den.lib.aspects.resolve "terranix" (cfg.den.lib.resolveEntity "terranix" { })
          );
        };
        expected = {
          nginx = true;
          tfProd = {
            ami = "ami-0123";
            tags.Env = "prod";
          };
          tfNoEnv = {
            ami = "ami-0123";
            tags = { };
          };
        };
      };
  };
}
