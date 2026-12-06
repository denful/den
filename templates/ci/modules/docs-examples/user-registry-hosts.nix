# The `den.users.<name>.hosts` examples in docs/src/content/docs/guides/user-registry.mdx
# and the `den.lib.cond` and `den.predicates` entries of the reference.
{ denTest, lib, ... }:
let
  h = "x86_64-linux";
  usersOf = den: host: builtins.attrNames den.hosts.${h}.${host}.users;
  bootable = {
    boot.loader.grub.enable = false;
    fileSystems."/" = {
      device = "/dev/null";
      fsType = "ext4";
    };
  };
  hosts = {
    den.hosts.${h} = {
      igloo.environment = "prod";
      iceberg.environment = "dev";
    };
  };
in
{
  flake.tests.docs-user-registry-hosts = {

    test-guide-example = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.users.tux.hosts = [ "iceberg" ];
        den.users.alice.hosts = [ (den.lib.cond.eq [ "host" "environment" ] "prod") ];
        den.users.bob.hosts = [ (den.lib.cond.predicate "isProd") ];
        den.predicates.isProd = { host, ... }: (host.environment or null) == "prod";
        expr = {
          igloo = usersOf den "igloo";
          iceberg = usersOf den "iceberg";
          registry = builtins.attrNames den.users;
        };
        expected = {
          igloo = [
            "alice"
            "bob"
          ];
          iceberg = [ "tux" ];
          registry = [
            "alice"
            "bob"
            "tux"
          ];
        };
      }
    );

    test-cond-reference-example = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.users.alice = {
          team = "ops";
          hosts = [
            (den.lib.cond.all [
              (den.lib.cond.eq [ "host" "environment" ] "prod")
              (den.lib.cond.eq [ "user" "team" ] "ops")
            ])
          ];
        };
        expr = {
          igloo = usersOf den "igloo";
          iceberg = usersOf den "iceberg";
        };
        expected = {
          igloo = [ "alice" ];
          iceberg = [ ];
        };
      }
    );

    test-always-any-not = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.users.tux.hosts = [ den.lib.cond.always ];
        den.users.pingu.hosts = [ (den.lib.cond.not den.lib.cond.always) ];
        den.users.alice.hosts = [
          (den.lib.cond.any [
            (den.lib.cond.eq [ "host" "name" ] "iceberg")
            (den.lib.cond.eq [ "host" "environment" ] "nowhere")
          ])
        ];
        expr = {
          igloo = usersOf den "igloo";
          iceberg = usersOf den "iceberg";
        };
        expected = {
          igloo = [ "tux" ];
          iceberg = [
            "alice"
            "tux"
          ];
        };
      }
    );

    # A condition's `user` is the registry's data: a schema default isn't there.
    test-user-schema-default-not-a-field = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.schema.user.imports = [
          {
            options.team = lib.mkOption {
              type = lib.types.str;
              default = "ops";
            };
          }
        ];
        den.users.tux.hosts = [ (den.lib.cond.eq [ "user" "team" ] "ops") ];
        expr = usersOf den "igloo";
        expectedError = {
          type = "ThrownError";
          msg = "user has no `team`";
        };
      }
    );

    # A predicate is a whole entry, not an operand of a condition.
    test-predicate-inside-all = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.predicates.isProd = { host, ... }: (host.environment or null) == "prod";
        den.users.tux.hosts = [ (den.lib.cond.all [ (den.lib.cond.predicate "isProd") ]) ];
        expr = usersOf den "igloo";
        expectedError = {
          type = "ThrownError";
          msg = "can't decide";
        };
      }
    );

    test-hosts-beside-function = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.users.tux = lib.mkMerge [
          { hosts = [ "igloo" ]; }
          (
            { host, ... }:
            {
              motd = "Welcome to ${host.name}";
            }
          )
        ];
        expr = {
          igloo = usersOf den "igloo";
          motd = den.hosts.${h}.igloo.users.tux.motd;
          delivered = den.hosts.${h}.igloo.users.tux ? hosts;
        };
        expected = {
          igloo = [ "tux" ];
          motd = "Welcome to igloo";
          delivered = false;
        };
      }
    );

    test-inline-function-suppressed = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.migrations.anonymous-predicates.suppressWarnings = true;
        den.users.tux.hosts = [ ({ host, ... }: (host.environment or null) == "dev") ];
        expr = usersOf den "iceberg";
        expected = [ "tux" ];
      }
    );

    # A host choosing users from its own fields, no registry involved.
    test-host-side-mkif = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.schema.host.imports = [
          (
            { config, ... }:
            {
              users = lib.mkIf (config.environment == "prod") { alice = { }; };
            }
          )
        ];
        expr = {
          igloo = usersOf den "igloo";
          iceberg = usersOf den "iceberg";
        };
        expected = {
          igloo = [ "alice" ];
          iceberg = [ ];
        };
      }
    );

    # An entry that throws as a whole fails the build of a host that doesn't list it.
    test-broken-entry-stops-every-host = denTest (
      { config, ... }:
      {
        den.aspects.igloo.nixos = bootable;
        den.hosts.${h}.igloo.users.tux = { };
        den.users.carol = throw "carol is broken";
        expr = config.flake.nixosConfigurations.igloo.config.networking.hostName;
        expectedError = {
          type = "ThrownError";
          msg = "carol is broken";
        };
      }
    );
  };
}
