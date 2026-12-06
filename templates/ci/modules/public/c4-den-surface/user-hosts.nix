# `den.users.<n>.hosts`: a registry user lists where it goes, by host name, `den.lib.cond` condition or
# named predicate. Each match adds the user to that host's own `users`, beside any host listing.
{ denTest, lib, ... }:
let
  h = "x86_64-linux";
  fixture = {
    den.schema.user.imports = [
      {
        options.shell = lib.mkOption {
          type = lib.types.str;
          default = "bash";
        };
        options.groups = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
        };
      }
    ];
    den.hosts.${h} = {
      igloo.environment = "prod";
      iceberg.environment = "dev";
    };
  };
  on = den: host: den.hosts.${h}.${host}.users;
  prodCond = den: den.lib.cond.eq [ "host" "environment" ] "prod";
in
{
  flake.tests.user-hosts = {

    test-host-name-assigns = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux.hosts = [ "igloo" ];
        expr = {
          igloo = (on den "igloo") ? tux;
          iceberg = (on den "iceberg") ? tux;
        };
        expected = {
          igloo = true;
          iceberg = false;
        };
      }
    );

    # A user both listed by the host and assigned from its side is one user, the registry's
    # definitions delivered once.
    test-host-and-user-side-overlap = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux = {
          hosts = [ "igloo" ];
          shell = lib.mkDefault "zsh";
          groups = [ "wheel" ];
        };
        den.hosts.${h}.igloo.users.tux.shell = "fish";
        expr = {
          names = builtins.attrNames (on den "igloo");
          inherit (den.hosts.${h}.igloo.users.tux) shell groups;
        };
        expected = {
          names = [ "tux" ];
          shell = "fish";
          groups = [ "wheel" ];
        };
      }
    );

    # A whole registry entry at mkDefault still wins on a host that only the user side assigns.
    test-whole-entry-mkdefault-assignment-only = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux = lib.mkDefault {
          shell = "zsh";
          hosts = [ "igloo" ];
        };
        expr = den.hosts.${h}.igloo.users.tux.shell;
        expected = "zsh";
      }
    );

    test-registry-plain-conflicts-with-host = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux = {
          hosts = [ "igloo" ];
          shell = "zsh";
        };
        den.hosts.${h}.igloo.users.tux.shell = "fish";
        expr = den.hosts.${h}.igloo.users.tux.shell;
        expectedError = {
          type = "ThrownError";
          msg = "conflicting definition";
        };
      }
    );

    test-registry-mkforce-wins = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux = {
          hosts = [ "igloo" ];
          shell = lib.mkForce "zsh";
        };
        den.hosts.${h}.igloo.users.tux.shell = "fish";
        expr = den.hosts.${h}.igloo.users.tux.shell;
        expected = "zsh";
      }
    );

    test-condition-assigns = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux.hosts = [ (prodCond den) ];
        expr = {
          igloo = (on den "igloo") ? tux;
          iceberg = (on den "iceberg") ? tux;
        };
        expected = {
          igloo = true;
          iceberg = false;
        };
      }
    );

    test-condition-reads-user-fields = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux = {
          team = "ops";
          hosts = [
            (den.lib.cond.all [
              (prodCond den)
              (den.lib.cond.eq [ "user" "team" ] "ops")
            ])
          ];
        };
        expr = (on den "igloo") ? tux;
        expected = true;
      }
    );

    test-named-predicate-two-users = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.predicates.isProd = { host, ... }: (host.environment or null) == "prod";
        den.users.alice.hosts = [ (den.lib.cond.predicate "isProd") ];
        den.users.bob.hosts = [ (den.lib.cond.predicate "isProd") ];
        expr = {
          igloo = builtins.attrNames (on den "igloo");
          iceberg = builtins.attrNames (on den "iceberg");
        };
        expected = {
          igloo = [
            "alice"
            "bob"
          ];
          iceberg = [ ];
        };
      }
    );

    test-entries-combine-as-or = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux.hosts = [
          "iceberg"
          (prodCond den)
        ];
        expr = {
          igloo = (on den "igloo") ? tux;
          iceberg = (on den "iceberg") ? tux;
        };
        expected = {
          igloo = true;
          iceberg = true;
        };
      }
    );

    test-unknown-host-name-is-an-error = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux.hosts = [ "nowhere" ];
        expr = (on den "igloo") ? tux;
        expectedError = {
          type = "ThrownError";
          msg = "names host 'nowhere', but no host by that name is declared";
        };
      }
    );

    test-ambiguous-host-name-is-an-error = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.hosts.aarch64-linux.igloo = { };
        den.users.tux.hosts = [ "igloo" ];
        expr = (on den "igloo") ? tux;
        expectedError = {
          type = "ThrownError";
          msg = "which is declared on";
        };
      }
    );

    test-missing-predicate-is-an-error = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux.hosts = [ (den.lib.cond.predicate "nope") ];
        expr = (on den "igloo") ? tux;
        expectedError = {
          type = "ThrownError";
          msg = "den.predicates has no such predicate";
        };
      }
    );

    test-malformed-entry-is-an-error = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux.hosts = [ 3 ];
        expr = (on den "igloo") ? tux;
        expectedError = {
          type = "ThrownError";
          msg = "an entry is a host name";
        };
      }
    );

    test-bad-entry-fails-beside-a-match = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux.hosts = [
          "igloo"
          "nowhere"
        ];
        expr = (on den "igloo") ? tux;
        expectedError = {
          type = "ThrownError";
          msg = "no host by that name is declared";
        };
      }
    );

    test-misspelled-field-is-an-error = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux.hosts = [ (den.lib.cond.eq [ "host" "enviroment" ] "prod") ];
        expr = (on den "igloo") ? tux;
        expectedError = {
          type = "ThrownError";
          msg = "host has no `enviroment`";
        };
      }
    );

    test-function-entry-assigns-like-condition = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.migrations.anonymous-predicates.suppressWarnings = true;
        den.users.tux.hosts = [ ({ host, ... }: (host.environment or null) == "prod") ];
        expr = {
          igloo = (on den "igloo") ? tux;
          iceberg = (on den "iceberg") ? tux;
        };
        expected = {
          igloo = true;
          iceberg = false;
        };
      }
    );

    # A user's home-manager content and its NixOS account follow a `hosts`-only assignment.
    test-assigned-user-reaches-the-host = denTest (
      { den, config, ... }:
      {
        imports = [ fixture ];
        den.default.includes = [ den._.define-user ];
        den.aspects.igloo.nixos = {
          boot.loader.grub.enable = false;
          fileSystems."/" = {
            device = "/dev/null";
            fsType = "ext4";
          };
        };
        den.users.tux.hosts = [ "igloo" ];
        expr = {
          aspect = den.aspects ? tux;
          account = config.flake.nixosConfigurations.igloo.config.users.users ? tux;
        };
        expected = {
          aspect = true;
          account = true;
        };
      }
    );

    # The registry's definitions reach every assigned host; one host's own value stays its own.
    test-no-write-back-between-hosts = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux = {
          hosts = [
            "igloo"
            "iceberg"
          ];
          shell = lib.mkDefault "zsh";
        };
        den.hosts.${h}.igloo.users.tux.shell = "fish";
        expr = {
          igloo = den.hosts.${h}.igloo.users.tux.shell;
          iceberg = den.hosts.${h}.iceberg.users.tux.shell;
        };
        expected = {
          igloo = "fish";
          iceberg = "zsh";
        };
      }
    );

    test-hosts-read-view = denTest (
      { den, ... }:
      {
        imports = [
          fixture
          { den.users.tux.hosts = [ "igloo" ]; }
        ];
        den.users.tux.hosts = [ "iceberg" ];
        expr = builtins.length den.users.tux.hosts;
        expected = 2;
      }
    );

    # `hosts` is assignment metadata: a strict user schema needn't declare it, and a host user's own
    # declared `hosts` keeps the host's value.
    test-strict-user-schema = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.schema.user.isStrict = true;
        den.users.tux.hosts = [ "igloo" ];
        expr = den.hosts.${h}.igloo.users.tux.shell;
        expected = "bash";
      }
    );
    test-caller-declared-hosts-option-unaffected = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.schema.user.imports = [
          {
            options.hosts = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
            };
          }
        ];
        den.users.tux.hosts = [ "igloo" ];
        den.hosts.${h}.igloo.users.tux.hosts = [ "own" ];
        expr = den.hosts.${h}.igloo.users.tux.hosts;
        expected = [ "own" ];
      }
    );

    # Reading one host's user forces no other user's or host's fields.
    test-lazy = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux.hosts = [ (prodCond den) ];
        den.users.bob.shell = throw "den-test: bob forced";
        den.hosts.${h}.glacier.environment = throw "den-test: glacier forced";
        expr = den.hosts.${h}.igloo.users.tux.shell;
        expected = "bash";
      }
    );

    # `hosts` is read from the registry's data definitions; one set inside a function definition
    # assigns nothing.
    test-hosts-in-a-function-definition-is-not-read = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux =
          { ... }:
          {
            hosts = [ "igloo" ];
          };
        expr = (on den "igloo") ? tux;
        expected = false;
      }
    );

    # An entry that reads the host's users would wait on its own assignment: named, not a bare recursion.
    test-entry-reading-host-users-is-named = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.predicates.hasBob = { host, ... }: host.users ? bob;
        den.users.tux.hosts = [ (den.lib.cond.predicate "hasBob") ];
        expr = (on den "igloo") ? tux;
        expectedError = {
          type = "ThrownError";
          msg = "reads `host.users`";
        };
      }
    );

    # Finding the users that carry `hosts` reads each registry entry once; valid entries of every
    # shape still evaluate as before.
    test-top-level-mkif-entry-reading-config = denTest (
      { den, config, ... }:
      {
        imports = [
          fixture
          {
            options.flags.wheel = lib.mkOption {
              type = lib.types.bool;
              default = true;
            };
          }
        ];
        den.users.tux = lib.mkIf config.flags.wheel { groups = [ "wheel" ]; };
        den.users.bob = lib.mkIf (!config.flags.wheel) { groups = [ "never" ]; };
        den.users.carl.hosts = [ "iceberg" ];
        den.hosts.${h}.igloo.users = {
          tux = { };
          bob = { };
        };
        expr = {
          tux = den.hosts.${h}.igloo.users.tux.groups;
          bob = den.hosts.${h}.igloo.users.bob.groups;
          carl = (on den "iceberg") ? carl;
        };
        expected = {
          tux = [ "wheel" ];
          bob = [ ];
          carl = true;
        };
      }
    );
    test-mkif-entry-carrying-hosts = denTest (
      { den, config, ... }:
      {
        imports = [
          fixture
          {
            options.flags.assign = lib.mkOption {
              type = lib.types.bool;
              default = true;
            };
          }
        ];
        den.users.tux = lib.mkIf config.flags.assign { hosts = [ "igloo" ]; };
        den.users.bob.hosts = lib.mkIf false [ "igloo" ];
        expr = builtins.attrNames (on den "igloo");
        expected = [ "tux" ];
      }
    );
    test-function-entry-beside-assigned-users = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux =
          { host, ... }:
          {
            groups = [ host.name ];
          };
        den.users.bob.hosts = [ "igloo" ];
        den.hosts.${h}.igloo.users.tux = { };
        expr = {
          tux = den.hosts.${h}.igloo.users.tux.groups;
          names = builtins.attrNames (on den "igloo");
        };
        expected = {
          tux = [ "igloo" ];
          names = [
            "bob"
            "tux"
          ];
        };
      }
    );
    test-wrapped-entry-carrying-hosts = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux = lib.mkMerge [
          { hosts = [ "igloo" ]; }
          (lib.mkDefault { shell = "zsh"; })
        ];
        expr = den.hosts.${h}.igloo.users.tux.shell;
        expected = "zsh";
      }
    );

    # `hosts` written on its own beside a whole-entry mkDefault elsewhere doesn't outrank it.
    test-hosts-alone-beside-whole-entry-mkdefault = denTest (
      { den, ... }:
      {
        imports = [
          fixture
          { den.users.tux.hosts = [ "igloo" ]; }
        ];
        den.users.tux = lib.mkDefault { shell = "zsh"; };
        expr = den.hosts.${h}.igloo.users.tux.shell;
        expected = "zsh";
      }
    );

    # A registry entry's own `mkIf` condition may read a host's users: finding the users that carry
    # `hosts` reads only the entry's shape, never its conditions.
    test-mkif-entry-reads-other-host-users-no-hosts-anywhere = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.alice = lib.mkIf (den.hosts.${h}.iceberg.users ? bob) { shell = "zsh"; };
        den.hosts.${h} = {
          iceberg.users.bob = { };
          igloo.users.alice = { };
        };
        expr = builtins.attrNames (on den "iceberg");
        expected = [ "bob" ];
      }
    );
    test-mkif-entry-reads-host-users-delivers = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.alice = lib.mkIf (den.hosts.${h}.iceberg.users ? bob) { shell = "zsh"; };
        den.hosts.${h} = {
          iceberg.users.bob = { };
          igloo.users.alice = { };
        };
        expr = den.hosts.${h}.igloo.users.alice.shell;
        expected = "zsh";
      }
    );
    # A priority-wrapped definition left empty by removing `hosts` outranks nothing.
    test-mkforce-hosts-only-beside-whole-entry-mkdefault = denTest (
      { den, ... }:
      {
        imports = [
          fixture
          { den.users.tux = lib.mkForce { hosts = [ "igloo" ]; }; }
        ];
        den.users.tux = lib.mkDefault { shell = "zsh"; };
        expr = den.hosts.${h}.igloo.users.tux.shell;
        expected = "zsh";
      }
    );
    test-mkforce-hosts-only-beside-plain-field = denTest (
      { den, ... }:
      {
        imports = [
          fixture
          { den.users.tux = lib.mkForce { hosts = [ "igloo" ]; }; }
        ];
        den.users.tux.shell = "zsh";
        expr = den.hosts.${h}.igloo.users.tux.shell;
        expected = "zsh";
      }
    );
    test-hosts-not-a-list = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux.hosts = "igloo";
        expr = builtins.attrNames (on den "igloo");
        expectedError = {
          type = "ThrownError";
          msg = "den.users.tux.hosts must be a list";
        };
      }
    );

    # The data form beside a function: the function's fields reach the host, `hosts` assigns.
    test-hosts-beside-a-function-entry = denTest (
      { den, ... }:
      {
        imports = [ fixture ];
        den.users.tux = lib.mkMerge [
          { hosts = [ "igloo" ]; }
          (
            { host, ... }:
            {
              groups = [ host.name ];
            }
          )
        ];
        expr = den.hosts.${h}.igloo.users.tux.groups;
        expected = [ "igloo" ];
      }
    );

    # A host's users computed from `den.users` don't recurse: `den.users` reads no host, so neither a
    # declared option under it (C1), a user's field, nor its key set waits on the host being decided.
    test-host-users-from-declared-option = denTest (
      { lib, config, ... }:
      {
        options.den.users.reg = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.submodule {
              options.groups = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [ ];
              };
            }
          );
          default = { };
        };
        config = {
          den.users.reg.alice.groups = [ "admin" ];
          den.users.reg.bob.groups = [ "dev" ];
          den.hosts.${h}.igloo.users = lib.mapAttrs (_: _: { }) (
            lib.filterAttrs (_: u: builtins.elem "admin" u.groups) config.den.users.reg
          );
          expr = {
            host = builtins.attrNames config.den.hosts.${h}.igloo.users;
            reg = builtins.attrNames config.den.users.reg;
          };
          expected = {
            host = [ "alice" ];
            reg = [
              "alice"
              "bob"
            ];
          };
        };
      }
    );

    test-host-users-from-registry-field = denTest (
      { lib, config, ... }:
      {
        config = {
          den.users.alice.groups = [ "admin" ];
          den.users.bob.groups = [ "dev" ];
          den.hosts.${h}.igloo.users =
            lib.optionalAttrs (builtins.elem "admin" config.den.users.alice.groups) { alice = { }; }
            // {
              tux = { };
            };
          expr = {
            host = builtins.attrNames config.den.hosts.${h}.igloo.users;
            alice = config.den.hosts.${h}.igloo.users.alice.groups;
          };
          expected = {
            host = [
              "alice"
              "tux"
            ];
            alice = [ "admin" ];
          };
        };
      }
    );

    test-host-users-from-registry-names = denTest (
      { lib, config, ... }:
      {
        config = {
          den.users.alice.groups = [ "admin" ];
          den.users.bob = lib.mkIf false { groups = [ "x" ]; };
          den.hosts.${h}.igloo.users = lib.genAttrs (builtins.attrNames config.den.users) (_: { }) // {
            tux = { };
          };
          expr = {
            host = builtins.attrNames config.den.hosts.${h}.igloo.users;
            reg = builtins.attrNames config.den.users;
          };
          expected = {
            host = [
              "alice"
              "tux"
            ];
            reg = [ "alice" ];
          };
        };
      }
    );

    # The same with a user assigned from its own side: assignment and a listing computed from
    # `den.users` compose, and the assigned user is one user.
    test-host-users-from-registry-names-with-assignment = denTest (
      { den, config, ... }:
      {
        imports = [ fixture ];
        den.users.alice.groups = [ "admin" ];
        den.users.carl.hosts = [ (prodCond den) ];
        den.hosts.${h}.igloo.users = lib.genAttrs (builtins.attrNames config.den.users) (_: { });
        expr = {
          igloo = builtins.attrNames (on den "igloo");
          iceberg = builtins.attrNames (on den "iceberg");
          reg = builtins.attrNames config.den.users;
        };
        expected = {
          igloo = [
            "alice"
            "carl"
          ];
          iceberg = [ ];
          reg = [
            "alice"
            "carl"
          ];
        };
      }
    );
  };
}
