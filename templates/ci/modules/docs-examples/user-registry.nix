# The examples in docs/src/content/docs/hosts-and-users/shared-users.mdx and the
# `den.users` entries of reference/schema.mdx.
{ denTest, lib, ... }:
let
  h = "x86_64-linux";
  usersOf = den: host: den.hosts.${h}.${host}.users;
  tux = den: host: (usersOf den host).tux;
  # Enough of a NixOS host to build its config.
  bootable = {
    boot.loader.grub.enable = false;
    fileSystems."/" = {
      device = "/dev/null";
      fsType = "ext4";
    };
  };
  conflict = {
    type = "ThrownError";
    msg = "conflicting definition";
  };
  # One row of the guide's priority table: the registry's and a host's `shell`.
  row =
    reg: host: outcome:
    denTest (
      { den, ... }:
      {
        den.users.tux.shell = reg;
        den.hosts.${h}.igloo.users.tux = lib.optionalAttrs (host != null) { shell = host; };
        expr = (tux den "igloo").shell;
      }
      // outcome
    );
in
{
  flake.tests.docs-user-registry = {

    test-declare = denTest (
      { den, ... }:
      {
        den.users.tux = {
          shell = lib.mkDefault "zsh";
          groups = [ "wheel" ];
        };
        den.hosts.x86_64-linux = {
          igloo.users.tux = { };
          iceberg.users.tux = {
            shell = "fish";
            groups = [ "video" ];
          };
        };
        expr = {
          igloo = {
            inherit (tux den "igloo") shell groups;
          };
          iceberg = {
            inherit (tux den "iceberg") shell;
            groups = lib.sort lib.lessThan (tux den "iceberg").groups;
          };
          registry = den.users.tux.shell;
        };
        expected = {
          igloo = {
            shell = "zsh";
            groups = [ "wheel" ];
          };
          iceberg = {
            shell = "fish";
            groups = [
              "video"
              "wheel"
            ];
          };
          registry = "zsh";
        };
      }
    );

    test-function-entry = denTest (
      { den, ... }:
      {
        den.users.tux =
          { host, ... }:
          {
            motd = "Welcome to ${host.name}";
          };
        den.hosts.${h}.igloo.users.tux = { };
        expr = (tux den "igloo").motd;
        expected = "Welcome to igloo";
      }
    );

    test-row-default-alone = row (lib.mkDefault "zsh") null { expected = "zsh"; };
    test-row-default-host-plain = row (lib.mkDefault "zsh") "fish" { expected = "fish"; };
    test-row-plain-both = row "zsh" "fish" { expectedError = conflict; };
    test-row-force = row (lib.mkForce "zsh") "fish" { expected = "zsh"; };
    test-row-equal = row "zsh" "zsh" { expected = "zsh"; };

    # A whole-entry mkDefault loses as a whole to a plain `{ }` listing.
    test-whole-entry-default-dropped = denTest (
      { den, ... }:
      {
        den.users.tux = lib.mkDefault { shell = "zsh"; };
        den.hosts.${h}.igloo.users.tux = { };
        expr = (tux den "igloo") ? shell;
        expected = false;
      }
    );

    test-computed-host-users = denTest (
      { den, ... }:
      {
        den.users.tux.groups = [ "wheel" ];
        den.users.pingu.groups = [ "video" ];
        den.hosts.x86_64-linux.igloo.users = lib.mapAttrs (_: _: { }) (
          lib.filterAttrs (_: user: lib.elem "wheel" (user.groups or [ ])) den.users
        );
        den.hosts.x86_64-linux.iceberg.users.alice = { };
        expr = {
          igloo = builtins.attrNames (usersOf den "igloo");
          igloo-groups = (tux den "igloo").groups;
          registry = builtins.attrNames den.users;
        };
        expected = {
          igloo = [ "tux" ];
          igloo-groups = [ "wheel" ];
          registry = [
            "pingu"
            "tux"
          ];
        };
      }
    );

    # A user listed on a host that has no entry for it is the host's alone.
    test-unregistered-host-user = denTest (
      { den, ... }:
      {
        den.users.tux.shell = "zsh";
        den.hosts.x86_64-linux.igloo.users = {
          alice = { };
          tux = { };
        };
        expr = {
          registry = builtins.attrNames den.users;
          igloo = builtins.attrNames (usersOf den "igloo");
        };
        expected = {
          registry = [ "tux" ];
          igloo = [
            "alice"
            "tux"
          ];
        };
      }
    );

    # A host listing a user named after a declared option fails every host's build.
    test-declared-option-collision-stops-other-host = denTest (
      { config, ... }:
      {
        options.den.users.registry = lib.mkOption {
          type = lib.types.attrsOf lib.types.raw;
          default = { };
        };
        config = {
          den.aspects.igloo.nixos = bootable;
          den.aspects.bad.nixos = bootable;
          den.hosts.x86_64-linux = {
            igloo.users.tux = { };
            bad.users.registry = { };
          };
          expr = config.flake.nixosConfigurations.igloo.config.networking.hostName;
          expectedError = {
            type = "ThrownError";
            msg = "den.users.registry is a declared option, not a user";
          };
        };
      }
    );

    # An unlisted registry entry without `hosts` contributes nothing to any host.
    test-unlisted-entry-adds-to-no-host = denTest (
      { den, ... }:
      {
        den.users.unlisted.shell = "zsh";
        den.hosts.${h}.igloo.users.tux = { };
        expr = builtins.attrNames (usersOf den "igloo");
        expected = [ "tux" ];
      }
    );

    # Reading `den.users`: attrset/list merges, mkBefore/mkAfter, absence of host-only/schema-default/mkIf-false entries,
    # mkIf-false field listed but throwing on read, weaker whole-entry mkDefault absent, function entry reading name,
    # list element wrapper kept in den.users & freeform host list vs discharged on declared listOf option, and shape conflict.
    test-reading-den-users-rules = denTest (
      { den, ... }:
      {
        imports = [
          {
            den.schema.user.imports = [
              {
                options.schemaOnly = lib.mkOption {
                  type = lib.types.str;
                  default = "from-schema";
                };
                options.declaredList = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                };
              }
            ];
            den.hosts.${h}.igloo.users.tux.hostOnly = "from-host";
            den.users.tux = {
              nested.a = 1;
              groups = [ "mid" ];
              declaredList = [ (lib.mkForce "x") ];
              freeList = [ (lib.mkForce "x") ];
              falseField = lib.mkIf false "nope";
            };
            den.users.ghost = lib.mkIf false { shell = "zsh"; };
            den.users.prioUser = lib.mkDefault { weakOnly = "w"; };
            den.users.fnUser =
              { name, host, ... }:
              {
                motd = "hi ${host.name}";
                label = name;
              };
            den.users.conflictUser.x = {
              a = 1;
            };
          }
          {
            den.users.tux = {
              nested.b = 2;
              groups = lib.mkMerge [
                (lib.mkBefore [ "first" ])
                (lib.mkAfter [ "last" ])
              ];
            };
            den.users.prioUser = {
              strong = "s";
            };
            den.users.conflictUser.x = [ 1 ];
          }
        ];

        expr = {
          nested = den.users.tux.nested;
          groups = den.users.tux.groups;
          hasHostOnly = den.users.tux ? hostOnly;
          hasSchemaOnly = den.users.tux ? schemaOnly;
          hasGhost = den.users ? ghost;
          hasFalseField = den.users.tux ? falseField;
          readFalseFieldFails = !(builtins.tryEval (den.users.tux.falseField or "fallback")).success;
          hostHasFalseField = (tux den "igloo") ? falseField;
          regDeclaredElemType = (builtins.head den.users.tux.declaredList)._type or null;
          hostDeclaredList = (tux den "igloo").declaredList;
          hostFreeListElemType = (builtins.head (tux den "igloo").freeList)._type or null;
          wholePrioHasWeak = den.users.prioUser ? weakOnly;
          wholePrioStrong = den.users.prioUser.strong;
          fnLabel = den.users.fnUser.label;
          shapeConflictFails = !(builtins.tryEval den.users.conflictUser.x).success;
        };
        expected = {
          nested = {
            a = 1;
            b = 2;
          };
          groups = [
            "first"
            "mid"
            "last"
          ];
          hasHostOnly = false;
          hasSchemaOnly = false;
          hasGhost = false;
          hasFalseField = true;
          readFalseFieldFails = true;
          hostHasFalseField = false;
          regDeclaredElemType = "override";
          hostDeclaredList = [ "x" ];
          hostFreeListElemType = "override";
          wholePrioHasWeak = false;
          wholePrioStrong = "s";
          fnLabel = "fnUser";
          shapeConflictFails = true;
        };
      }
    );

    # A custom declared list type such as lib.types.uniq (listOf str) refuses two plain lists at the
    # same priority, while priorities (mkDefault) still apply.
    test-uniq-list-refuses-plain-both = denTest (
      { den, ... }:
      {
        den.schema.user.imports = [
          {
            options.roles = lib.mkOption {
              type = lib.types.uniq (lib.types.listOf lib.types.str);
              default = [ ];
            };
          }
        ];
        den.users.tux.roles = [ "wheel" ];
        den.hosts.${h}.igloo.users.tux.roles = [ "video" ];
        expr = (tux den "igloo").roles;
        expectedError = {
          type = "ThrownError";
          msg = "defined multiple times while it's expected to be unique";
        };
      }
    );

    test-uniq-list-allows-default-override = denTest (
      { den, ... }:
      {
        den.schema.user.imports = [
          {
            options.roles = lib.mkOption {
              type = lib.types.uniq (lib.types.listOf lib.types.str);
              default = [ ];
            };
          }
        ];
        den.users.tux.roles = lib.mkDefault [ "wheel" ];
        den.hosts.${h}.igloo.users.tux.roles = [ "video" ];
        expr = (tux den "igloo").roles;
        expected = [ "video" ];
      }
    );

    # A declared option under den.users keeps its own type and coexists as a key beside users.
    test-declared-option-coexists-with-users = denTest (
      { den, ... }:
      {
        options.den.users.registry = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
        };
        config = {
          den.users.registry.alice = "alice@example.com";
          den.users.tux.shell = "zsh";
          expr = {
            keys = builtins.sort (a: b: a < b) (builtins.attrNames den.users);
            alice = den.users.registry.alice;
            tuxShell = den.users.tux.shell;
          };
          expected = {
            keys = [
              "registry"
              "tux"
            ];
            alice = "alice@example.com";
            tuxShell = "zsh";
          };
        };
      }
    );
  };
}
