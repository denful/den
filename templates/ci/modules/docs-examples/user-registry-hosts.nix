# The `den.users.<name>.hosts` examples in docs/src/content/docs/hosts-and-users/shared-users.mdx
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

    # Positive control: a throwing field inside an entry does not break other hosts when unread.
    test-throwing-field-does-not-break-other-hosts = denTest (
      { config, ... }:
      {
        den.aspects.igloo.nixos = bootable;
        den.hosts.${h}.igloo.users.tux = { };
        den.users.carol.broken = throw "bad field";
        expr = config.flake.nixosConfigurations.igloo.config.networking.hostName;
        expected = "nixos";
      }
    );

    # A throwing freeform field does not fail reading another field from den.users, but evaluating
    # another field on a host user (even a declared option) can force it through freeform merging.
    test-throwing-field-registry-vs-host-user = denTest (
      { den, ... }:
      {
        den.schema.user.imports = [
          {
            options.safe = lib.mkOption {
              type = lib.types.str;
              default = "safe";
            };
          }
        ];
        den.hosts.${h}.igloo.users.tux = { };
        den.users.tux = {
          okay = "ok";
          broken = throw "bad field";
        };
        expr = {
          registryOkay = den.users.tux.okay;
          hostOkayFails = !(builtins.tryEval den.hosts.${h}.igloo.users.tux.okay).success;
          hostSafeFails = !(builtins.tryEval den.hosts.${h}.igloo.users.tux.safe).success;
        };
        expected = {
          registryOkay = "ok";
          hostOkayFails = true;
          hostSafeFails = true;
        };
      }
    );

    # Condition paths accept nested segments beyond the first checked field.
    test-cond-nested-path = denTest (
      { den, ... }:
      {
        den.hosts.${h} = {
          igloo.loc.city = "oslo";
          iceberg.loc.city = "bergen";
        };
        den.users.tux.hosts = [ (den.lib.cond.eq [ "host" "loc" "city" ] "oslo") ];
        expr = {
          igloo = usersOf den "igloo";
          iceberg = usersOf den "iceberg";
        };
        expected = {
          igloo = [ "tux" ];
          iceberg = [ ];
        };
      }
    );

    # Whole-entry mkDefault reaches a host assigned solely through `hosts` (mkOptionDefault { }).
    test-whole-entry-default-with-hosts = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.users.tux = lib.mkDefault {
          hosts = [ "igloo" ];
          shell = "zsh";
        };
        expr = {
          iglooUsers = usersOf den "igloo";
          shell = den.hosts.${h}.igloo.users.tux.shell;
        };
        expected = {
          iglooUsers = [ "tux" ];
          shell = "zsh";
        };
      }
    );

    # `hosts` inside a function-form entry assigns nothing and is delivered as an ordinary field
    # (kept on freeform user schemas, rejected on strict user schemas).
    test-hosts-inside-function-not-assigned = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.hosts.${h}.iceberg.users.tux = { };
        den.users.tux =
          { host, ... }:
          {
            hosts = [ "igloo" ];
            motd = host.name;
          };
        expr = {
          iglooHasTux = den.hosts.${h}.igloo.users ? tux;
          icebergHostsField = den.hosts.${h}.iceberg.users.tux.hosts;
        };
        expected = {
          iglooHasTux = false;
          icebergHostsField = [ "igloo" ];
        };
      }
    );

    test-hosts-inside-function-rejected-by-strict = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.schema.user.isStrict = true;
        den.hosts.${h}.iceberg.users.tux = { };
        den.users.tux =
          { host, ... }:
          {
            hosts = [ "igloo" ];
          };
        expr = den.hosts.${h}.iceberg.users.tux.name;
        expectedError = {
          type = "ThrownError";
          msg = "not declared on user";
        };
      }
    );

    # Refusal cases on den.users.<name>.hosts.
    test-refusal-unknown-host = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.users.tux.hosts = [ "nowhere" ];
        expr = usersOf den "igloo";
        expectedError = {
          type = "ThrownError";
          msg = "no host by that name is declared";
        };
      }
    );

    test-refusal-ambiguous-host = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.box = { };
        den.hosts.aarch64-linux.box = { };
        den.users.tux.hosts = [ "box" ];
        expr = builtins.attrNames den.hosts.x86_64-linux.box.users;
        expectedError = {
          type = "ThrownError";
          msg = "use a condition on `host.name` and `host.system`";
        };
      }
    );

    test-refusal-unknown-predicate = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.users.tux.hosts = [ (den.lib.cond.predicate "missing") ];
        expr = usersOf den "igloo";
        expectedError = {
          type = "ThrownError";
          msg = "den.predicates has no such predicate";
        };
      }
    );

    test-refusal-non-bool-predicate = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.predicates.bad = _: "not-a-bool";
        den.users.tux.hosts = [ (den.lib.cond.predicate "bad") ];
        expr = usersOf den "igloo";
        expectedError = {
          type = "ThrownError";
          msg = "not a bool";
        };
      }
    );

    test-refusal-non-list-hosts = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.users.tux.hosts = "igloo";
        expr = usersOf den "igloo";
        expectedError = {
          type = "ThrownError";
          msg = "must be a list of host names";
        };
      }
    );

    test-refusal-bad-entry-beside-match = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.users.tux.hosts = [
          "igloo"
          "nowhere"
        ];
        expr = usersOf den "igloo";
        expectedError = {
          type = "ThrownError";
          msg = "no host by that name is declared";
        };
      }
    );

    test-refusal-cyclic-host-users = denTest (
      { den, ... }:
      {
        imports = [ hosts ];
        den.predicates.cycle = { host, ... }: host.users ? tux;
        den.users.tux.hosts = [ (den.lib.cond.predicate "cycle") ];
        expr = usersOf den "igloo";
        expectedError = {
          type = "ThrownError";
          msg = "depends on the host's users";
        };
      }
    );
  };
}
