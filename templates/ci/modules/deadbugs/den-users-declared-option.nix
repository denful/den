# Regression: a config that declares its own option under `den.users` (a user
# registry at `den.users.registry`, read back as `config.den.users.registry`)
# worked while den had no `den.users`; den's registry must keep accepting it.
{ denTest, lib, ... }:
let
  # The declaration as a real config writes it: an extended user schema keyed by name.
  declaredRegistry =
    {
      lib,
      den,
      config,
      ...
    }:
    let
      inherit (lib) mkOption types;
      registryUserType = den.lib.schema.mkInstanceType {
        strict = false;
        extraModules = [
          (
            { name, config, ... }:
            {
              config._module.args.user = config;
              options = {
                userName = mkOption {
                  type = types.str;
                  default = name;
                };
                classes = mkOption {
                  type = types.listOf types.str;
                  default = [ "user" ];
                };
                aspect = mkOption {
                  type = types.raw;
                  default = den.aspects.${name} or { };
                };
                groups = mkOption {
                  type = types.listOf types.str;
                  default = [ ];
                };
              };
            }
          )
        ];
      } den.schema.user;
    in
    {
      options.den.users.registry = mkOption {
        type = types.attrsOf registryUserType;
        default = { };
        description = "User registry with extended schema";
      };
      options.__matched = mkOption {
        type = types.raw;
        readOnly = true;
        # Read as the config reads it: names filtered by groups.
        default = builtins.filter (
          n: builtins.elem "admin" (config.den.users.registry.${n}.groups or [ ])
        ) (builtins.attrNames config.den.users.registry);
      };
    };

  groupsOpt = {
    den.schema.user.imports = [
      {
        options.groups = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
        };
      }
    ];
  };

  # The declaration's entry type carries `groups`; a host user field beside it is another name.
  shellOpt = {
    den.schema.user.imports = [
      {
        options.shell = lib.mkOption {
          type = lib.types.str;
          default = "sh";
        };
      }
    ];
  };

  people = {
    den.users.registry = {
      alice.groups = [ "admin" ];
      bob.groups = [ "dev" ];
    };
  };

  userNames = den: builtins.attrNames den.hosts.x86_64-linux.igloo.users;

  # Equal-priority, ordered and conditional definitions of a declared option's list, each from its own import.
  alice = v: { den.users.registry.alice.groups = v; };
  orderCell =
    defs: expected:
    denTest (
      { config, ... }:
      {
        imports = [ declaredRegistry ] ++ map alice defs;
        expr = config.den.users.registry.alice.groups;
        inherit expected;
      }
    );
  # A declared root that is itself a list.
  tagsCell =
    defs: expected:
    denTest (
      { config, ... }:
      {
        imports = [
          {
            options.den.users.tags = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ "dflt" ];
            };
          }
        ]
        ++ map (v: { den.users.tags = v; }) defs;
        expr = config.den.users.tags;
        inherit expected;
      }
    );
in
{
  flake.tests.den-users-declared-option = {

    # The declared option keeps its own type and value, read back the config's way.
    test-declared-reads = denTest (
      { config, ... }:
      {
        imports = [
          declaredRegistry
          people
        ];
        expr = {
          matched = config.__matched;
          alice = config.den.users.registry.alice.userName;
        };
        expected = {
          matched = [ "alice" ];
          alice = "alice";
        };
      }
    );

    # Definitions of the declared option merge in the order they did before den had `den.users`.
    test-declared-list-order = denTest (
      { config, ... }:
      {
        imports = [
          declaredRegistry
          { den.users.registry.alice.groups = [ "a" ]; }
          { den.users.registry.alice.groups = [ "b" ]; }
          { den.users.registry.alice.groups = [ "c" ]; }
        ];
        expr = config.den.users.registry.alice.groups;
        expected = [
          "c"
          "b"
          "a"
        ];
      }
    );

    # Expected values are den main's (59e362e9), read from the same cells there.
    test-order-mixed =
      orderCell
        [
          [ "a" ]
          (lib.mkAfter [ "z" ])
          [ "b" ]
          (lib.mkBefore [ "0" ])
          [ "c" ]
        ]
        [ "0" "c" "b" "a" "z" ];
    test-order-priority-mkif =
      orderCell
        [
          (lib.mkDefault [ "d" ])
          [ "a" ]
          (lib.mkIf false [ "x" ])
          [ "b" ]
          (lib.mkIf true [ "c" ])
        ]
        [ "c" "b" "a" ];
    test-order-force =
      orderCell
        [
          [ "a" ]
          (lib.mkForce [ "f1" ])
          [ "b" ]
          (lib.mkForce [ "f2" ])
        ]
        [ "f2" "f1" ];
    test-order-whole-entry = denTest (
      { config, ... }:
      {
        imports = [
          declaredRegistry
          { den.users.registry = lib.mkIf true { alice.groups = [ "a" ]; }; }
          {
            den.users = lib.mkMerge [
              { registry.alice.groups = [ "b" ]; }
              { registry.alice.groups = [ "c" ]; }
            ];
          }
          { den.users.registry.alice = lib.mkOrder 900 { groups = [ "d" ]; }; }
        ];
        expr = config.den.users.registry.alice.groups;
        expected = [
          "c"
          "b"
          "a"
          "d"
        ];
      }
    );
    test-root-list-order =
      tagsCell
        [
          [ "a" ]
          [ "b" ]
          (lib.mkBefore [ "0" ])
          [ "c" ]
        ]
        [ "0" "a" "b" "c" ];
    test-root-list-default = tagsCell [ ] [ "dflt" ];
    test-root-list-type-error = denTest (
      { config, ... }:
      {
        options.den.users.tags = lib.mkOption { type = lib.types.listOf lib.types.str; };
        config = {
          den.users.tags = [ 1 ];
          expr = config.den.users.tags;
          expectedError = {
            type = "ThrownError";
            msg = "is not of type";
          };
        };
      }
    );

    # The fleet-demo shape: a declared registry, resolved onto a host by a policy, as on main.
    test-fleet-demo-shape = denTest (
      {
        den,
        config,
        igloo,
        ...
      }:
      {
        imports = [ declaredRegistry ];
        den.hosts.x86_64-linux.igloo.home-manager.enable = true;
        den.users.registry = {
          tux = {
            classes = [ "homeManager" ];
            groups = [ "admin" ];
          };
          pingu.groups = [ "dev" ];
        };
        den.policies.registry-users =
          { host, ... }:
          map (
            n: den.lib.policy.resolve.to "user" { user = config.den.users.registry.${n}; }
          ) config.__matched;
        den.schema.host.includes = [ den.policies.registry-users ];
        den.aspects.tux.homeManager.home.sessionVariables.FLEET = "yes";
        expr = {
          fleet = igloo.home-manager.users.tux.home.sessionVariables.FLEET or "<missing>";
          pingu = igloo.home-manager.users ? pingu;
          names = builtins.attrNames config.den.users;
          registry = builtins.attrNames config.den.users.registry;
        };
        expected = {
          fleet = "yes";
          pingu = false;
          names = [ "registry" ];
          registry = [
            "pingu"
            "tux"
          ];
        };
      }
    );

    # The option is not a user: nothing named `registry` or after its entries reaches a host.
    test-declared-not-a-user = denTest (
      { den, ... }:
      {
        imports = [
          declaredRegistry
          people
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        expr = {
          onHost = userNames den;
          names = builtins.attrNames den.users;
          # The user inventory den delivers from: entries only, the declared option is not one.
          inventory = builtins.attrNames den.__userRegistry.defs;
        };
        expected = {
          onHost = [ "tux" ];
          inventory = [ ];
          names = [ "registry" ];
        };
      }
    );

    # Ordinary registry users beside the declaration keep their delivery.
    test-declared-beside-user = denTest (
      { den, config, ... }:
      {
        imports = [
          shellOpt
          declaredRegistry
          people
        ];
        den.users.tux.shell = "zsh";
        den.hosts.x86_64-linux.igloo.users.tux = { };
        expr = {
          shell = den.hosts.x86_64-linux.igloo.users.tux.shell;
          read = den.users.tux.shell;
          matched = config.__matched;
        };
        expected = {
          shell = "zsh";
          read = "zsh";
          matched = [ "alice" ];
        };
      }
    );

    # A declared option tree (no option at its root) is a declaration too, not a user.
    test-declared-tree = denTest (
      { den, config, ... }:
      {
        options.den.users.site.motd = lib.mkOption {
          type = lib.types.str;
          default = "hi";
        };
        config = {
          den.users.tux = { };
          den.hosts.x86_64-linux.igloo.users.tux = { };
          expr = {
            motd = config.den.users.site.motd;
            onHost = userNames den;
            names = builtins.attrNames den.users;
          };
          expected = {
            motd = "hi";
            onHost = [ "tux" ];
            names = [
              "site"
              "tux"
            ];
          };
        };
      }
    );

    # Without a declaration, `registry` is an ordinary user name.
    test-user-named-registry = denTest (
      { den, ... }:
      {
        imports = [ groupsOpt ];
        den.users.registry.groups = [ "wheel" ];
        den.hosts.x86_64-linux.igloo.users.registry = { };
        expr = {
          groups = den.hosts.x86_64-linux.igloo.users.registry.groups;
          names = builtins.attrNames den.users;
        };
        expected = {
          groups = [ "wheel" ];
          names = [ "registry" ];
        };
      }
    );

    # With the declaration, a host listing a user named `registry` is refused on that host...
    test-listed-collides-host = denTest (
      { den, ... }:
      {
        imports = [
          groupsOpt
          declaredRegistry
          people
        ];
        den.hosts.x86_64-linux.igloo.users.registry = { };
        expr = den.hosts.x86_64-linux.igloo.users.registry.groups;
        expectedError = {
          type = "ThrownError";
          msg = "den.users.registry is a declared option, not a user";
        };
      }
    );
    # ...and only there: reading the option, or another host's users computed from it, forces no host.
    test-listed-collides-other-host-reads = denTest (
      { den, config, ... }:
      {
        imports = [
          groupsOpt
          declaredRegistry
          people
        ];
        den.hosts.x86_64-linux.bad.users.registry = { };
        den.hosts.x86_64-linux.igloo.users = lib.mapAttrs (_: _: { }) config.den.users.registry;
        expr = {
          names = builtins.attrNames den.users;
          registry = builtins.attrNames config.den.users.registry;
          igloo = userNames den;
          bad = builtins.tryEval (builtins.deepSeq den.hosts.x86_64-linux.bad.users.registry.groups null);
        };
        expected = {
          names = [ "registry" ];
          registry = [
            "alice"
            "bob"
          ];
          igloo = [
            "alice"
            "bob"
          ];
          bad = {
            success = false;
            value = false;
          };
        };
      }
    );

    # A host's users computed from a declared option, filtered by its entries' fields (den main evaluates it).
    # The registry user of the same name is still delivered beside the host's own, computed, field.
    test-host-users-from-declared = denTest (
      { den, config, ... }:
      {
        imports = [
          shellOpt
          declaredRegistry
          people
        ];
        den.users.alice.shell = "zsh";
        den.hosts.x86_64-linux.igloo.users = lib.mapAttrs (_: u: { inherit (u) groups; }) (
          lib.filterAttrs (_: u: builtins.elem "admin" u.groups) config.den.users.registry
        );
        expr = {
          host = userNames den;
          reg = builtins.attrNames config.den.users.registry;
          names = builtins.attrNames den.users;
          delivered = {
            inherit (den.hosts.x86_64-linux.igloo.users.alice) shell groups;
          };
        };
        expected = {
          host = [ "alice" ];
          reg = [
            "alice"
            "bob"
          ];
          names = [
            "alice"
            "registry"
          ];
          delivered = {
            shell = "zsh";
            groups = [ "admin" ];
          };
        };
      }
    );

    # One host per declared entry, each listing that user.
    test-hosts-from-declared = denTest (
      { den, config, ... }:
      {
        imports = [
          declaredRegistry
          people
        ];
        den.hosts.x86_64-linux = lib.mapAttrs (n: _: { users.${n} = { }; }) config.den.users.registry;
        expr = lib.mapAttrs (_: h: builtins.attrNames h.users) den.hosts.x86_64-linux;
        expected = {
          alice = [ "alice" ];
          bob = [ "bob" ];
        };
      }
    );

    # With the declaration and no host listing it, `den.users.registry` is the option:
    # a user-shaped definition there is checked against the option's type.
    test-declared-takes-definition = denTest (
      { config, ... }:
      {
        imports = [ declaredRegistry ];
        den.users.registry.groups = [ "wheel" ];
        expr = config.den.users.registry.groups.groups;
        expectedError = {
          type = "ThrownError";
          msg = "is not of type";
        };
      }
    );
  };
}
