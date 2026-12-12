# The "Configuration below a host" example in
# docs/src/content/docs/explanation/crossing-scopes.mdx, and its two traps.
{ denTest, ... }:
let
  etc = cfg: n: cfg.environment.etc.${n}.text or "<absent>";

  fixture =
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.aspects.igloo.nixos = {
        fileSystems."/" = {
          device = "/dev/null";
          fsType = "ext4";
        };
        boot.loader.grub.enable = false;
        users.users.tux.isNormalUser = true;
        environment.etc.base.text = "base";
      };
      den.aspects.proton.nixos.environment.etc.proton.text = "proton";
      den.aspects.steam = {
        includes = [ den.aspects.proton ];
        nixos =
          { config, lib, ... }:
          {
            environment.etc.steam.text = "steam";
            environment.etc.seen.text = lib.boolToString config.isSpecialisation;
          };
      };
    };

  # Verbatim from the page.
  example =
    { den, lib, ... }:
    let
      deliver =
        host: variant:
        den.lib.policy.mkPolicy "deliver-${variant.name}" (
          args:
          lib.optional (!(args ? user || args ? home)) (
            den.lib.policy.route {
              fromClass = "nixos";
              intoClass = host.class;
              reinstantiate = true;
              path = [
                "specialisation"
                variant.name
                "configuration"
              ];
              receiver = host;
            }
          )
        );
    in
    {
      # 1. The kind, under host, with a registry of records on each host.
      den.schema.variant = {
        inherits = [ den.schema.conf ];
        isEntity = true;
        parent = "host";
        options.class = lib.mkOption {
          type = lib.types.str;
          default = "nixos";
        };
      };
      den.schema.host.options.variants = lib.mkOption {
        type = lib.types.attrsOf (den.lib.schema.mkInstanceType { strict = false; } den.schema.variant);
        default = { };
      };

      # 2. The policy that resolves each record in its own scope.
      den.policies.host-to-variants =
        { host, ... }@args:
        lib.optionals (!(args ? variant || args ? user || args ? home)) (
          lib.mapAttrsToList (
            _: variant:
            den.lib.policy.resolve.to.withIncludes "variant" [ (deliver host variant) ] { inherit variant; }
          ) host.variants
        );
      den.schema.host.includes = [ den.policies.host-to-variants ];

      # 3. Use it.
      den.hosts.x86_64-linux.igloo.variants.gaming.includes = [ den.aspects.steam ];
    };

  # The example with one piece changed: a bare record, or no reinstantiate.
  trap =
    {
      bare ? false,
      reinstantiate ? true,
    }:
    { den, lib, ... }:
    {
      den.schema.variant = {
        inherits = [ den.schema.conf ];
        isEntity = true;
        parent = "host";
        options.class = lib.mkOption {
          type = lib.types.str;
          default = "nixos";
        };
      };
      den.schema.host.options.variants = lib.mkOption {
        type = lib.types.attrsOf (den.lib.schema.mkInstanceType { strict = false; } den.schema.variant);
        default = { };
      };
      den.schema.host.includes = [
        (den.lib.policy.mkPolicy "host-to-variants" (
          { host, ... }@args:
          lib.optionals (!(args ? variant || args ? user || args ? home)) (
            lib.mapAttrsToList (
              _: variant:
              den.lib.policy.resolve.to.withIncludes "variant"
                [
                  (den.lib.policy.mkPolicy "deliver-${variant.name}" (
                    a:
                    lib.optional (!(a ? user || a ? home)) (
                      den.lib.policy.route {
                        fromClass = "nixos";
                        intoClass = host.class;
                        inherit reinstantiate;
                        path = [
                          "specialisation"
                          variant.name
                          "configuration"
                        ];
                        receiver = host;
                      }
                    )
                  ))
                ]
                {
                  variant = if bare then { inherit (variant) name includes; } else variant;
                }
            ) host.variants
          )
        ))
      ];
      den.hosts.x86_64-linux.igloo.variants.gaming.includes = [ den.aspects.steam ];
    };

  observe = igloo: {
    spec = map (etc igloo.specialisation.gaming.configuration) [
      "steam"
      "proton"
      "base"
      "seen"
    ];
    base = map (etc igloo) [
      "steam"
      "proton"
    ];
  };
in
{
  flake.tests.docs-crossing-scopes-below-a-host = {
    test-example = denTest (
      {
        den,
        lib,
        igloo,
        ...
      }@a:
      {
        imports = [
          (fixture a)
          (example a)
        ];
        expr = observe igloo;
        expected = {
          spec = [
            "steam"
            "proton"
            "base"
            "true"
          ];
          base = [
            "<absent>"
            "<absent>"
          ];
        };
      }
    );

    test-trap-bare-record-leaks-into-base = denTest (
      {
        den,
        lib,
        igloo,
        ...
      }@a:
      {
        imports = [
          (fixture a)
          (trap { bare = true; } a)
        ];
        expr = (observe igloo).base;
        expected = [
          "steam"
          "proton"
        ];
      }
    );

    test-trap-no-reinstantiate-sees-base-config = denTest (
      {
        den,
        lib,
        igloo,
        ...
      }@a:
      {
        imports = [
          (fixture a)
          (trap { reinstantiate = false; } a)
        ];
        expr = builtins.elem "false" (
          builtins.filter (x: x != "") (
            builtins.split "\n" (etc igloo.specialisation.gaming.configuration "seen")
          )
        );
        expected = true;
      }
    );
  };
}
