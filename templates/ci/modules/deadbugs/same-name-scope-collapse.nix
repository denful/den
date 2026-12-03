# Same-named hosts or homes on two systems resolved into one walked scope are
# refused by name instead of merging; a host's or home's registry path is its
# internal declaration key.
{ denTest, lib, ... }:
let
  # One environment whose policies resolve the hosts and homes each lists.
  env =
    policies:
    { den, ... }:
    {
      imports = [
        {
          den.policies = builtins.mapAttrs (
            _: entitiesOf:
            { environment, ... }:
            map (e: den.lib.policy.resolve.to e.kind { ${e.kind} = e.record; }) (entitiesOf den)
          ) policies;
        }
      ];
      den.schema.environment.isEntity = true;
      den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
      den.policies.test-env-walk =
        { system, ... }:
        lib.optional (system == "x86_64-linux") (
          den.lib.policy.resolve.to "environment" { environment.name = "prod"; }
        );
      den.schema.flake-system.includes = [ den.policies.test-env-walk ];
      den.schema.environment.includes = map (n: den.policies.${n}) (builtins.attrNames policies);
    };
  host = system: name: den: {
    kind = "host";
    record = den.hosts.${system}.${name};
  };
  shelves = {
    den.hosts.x86_64-linux.shelf = { };
    den.hosts.aarch64-linux.shelf = { };
  };
  walked = den: builtins.length den.__fleet.imports >= 0;
  clash =
    kind: name:
    "den: two `${kind}` declarations, aarch64-linux/${name} and x86_64-linux/${name}, resolve to the same scope 'environment=prod,${kind}=${name},system=x86_64-linux'";
  refused = kind: name: {
    type = "ThrownError";
    msg = clash kind name;
  };
in
{
  flake.tests.same-name-scope-collapse = {

    # The key is the registry path, set by the registry for hosts and homes.
    test-declkey-is-registry-path = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.hosts.aarch64-linux.igloo = { };
        den.homes.x86_64-linux.pingu = { };
        expr = [
          den.hosts.x86_64-linux.igloo.__declKey
          den.hosts.aarch64-linux.igloo.__declKey
          den.homes.x86_64-linux.pingu.__declKey
        ];
        expected = [
          "x86_64-linux/igloo"
          "aarch64-linux/igloo"
          "x86_64-linux/pingu"
        ];
      }
    );

    # An overridden `system` doesn't move the key.
    test-declkey-ignores-system-override = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.shelf.system = "aarch64-linux";
        expr = den.hosts.x86_64-linux.shelf.__declKey;
        expected = "x86_64-linux/shelf";
      }
    );

    # A user can't define it.
    test-declkey-read-only = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo.__declKey = "aarch64-linux/igloo";
        expr = den.hosts.x86_64-linux.igloo.__declKey;
        expectedError = {
          type = "ThrownError";
          msg = "read-only";
        };
      }
    );

    # It isn't identity: same-named hosts on two systems keep one id_hash.
    test-declkey-not-identity = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.shelf = { };
        den.hosts.aarch64-linux.shelf = { };
        expr = den.hosts.x86_64-linux.shelf.id_hash == den.hosts.aarch64-linux.shelf.id_hash;
        expected = true;
      }
    );

    # Reading it forces no other field.
    test-declkey-forces-nothing = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.shelf = {
          instantiate = throw "den-test: instantiate forced";
          description = throw "den-test: description forced";
        };
        expr = den.hosts.x86_64-linux.shelf.__declKey;
        expected = "x86_64-linux/shelf";
      }
    );

    # One environment resolving both shelves: refused, with one message in either order.
    test-hosts-x86-first = denTest (
      { den, ... }:
      {
        imports = [
          shelves
          (env {
            test-hosts = den: [
              (host "x86_64-linux" "shelf" den)
              (host "aarch64-linux" "shelf" den)
            ];
          })
        ];
        expr = walked den;
        expectedError = refused "host" "shelf";
      }
    );
    test-hosts-arm-first = denTest (
      { den, ... }:
      {
        imports = [
          shelves
          (env {
            test-hosts = den: [
              (host "aarch64-linux" "shelf" den)
              (host "x86_64-linux" "shelf" den)
            ];
          })
        ];
        expr = walked den;
        expectedError = refused "host" "shelf";
      }
    );
    test-hosts-two-policies = denTest (
      { den, ... }:
      {
        imports = [
          shelves
          (env {
            test-px = den: [ (host "x86_64-linux" "shelf" den) ];
            test-pa = den: [ (host "aarch64-linux" "shelf" den) ];
          })
        ];
        expr = walked den;
        expectedError = refused "host" "shelf";
      }
    );
    test-homes = denTest (
      { den, ... }:
      {
        imports = [
          (env {
            test-homes = den: [
              {
                kind = "home";
                record = den.homes.x86_64-linux.pingu;
              }
              {
                kind = "home";
                record = den.homes.aarch64-linux.pingu;
              }
            ];
          })
        ];
        den.homes.x86_64-linux.pingu = { };
        den.homes.aarch64-linux.pingu = { };
        expr = walked den;
        expectedError = refused "home" "pingu";
      }
    );

    # A host-scope policy re-resolving the other system's declaration re-enters
    # the scope: refused at the re-entry.
    test-foreign-reentry = denTest (
      { den, ... }:
      {
        imports = [
          shelves
          (env { test-hosts = den: [ (host "x86_64-linux" "shelf" den) ]; })
        ];
        den.policies.test-reenter =
          { host, ... }:
          lib.optional (host.__declKey or null == "x86_64-linux/shelf") (
            den.lib.policy.resolve.to "host" { host = den.hosts.aarch64-linux.shelf; }
          );
        den.schema.host.includes = [ den.policies.test-reenter ];
        expr = walked den;
        expectedError = refused "host" "shelf";
      }
    );

    # A sibling host's policy resolving the other system's shelf lands on the
    # shelf's scope from another parent: refused, in either order.
    test-cross-parent = denTest (
      { den, ... }:
      {
        imports = [
          shelves
          (env {
            test-hosts = den: [
              (host "x86_64-linux" "shelf" den)
              (host "x86_64-linux" "igloo" den)
            ];
          })
        ];
        den.hosts.x86_64-linux.igloo = { };
        den.policies.test-cross =
          { host, ... }:
          lib.optional (host.name == "igloo") (
            den.lib.policy.resolve.to "host" { host = den.hosts.aarch64-linux.shelf; }
          );
        den.schema.host.includes = [ den.policies.test-cross ];
        expr = walked den;
        expectedError = refused "host" "shelf";
      }
    );
    test-cross-parent-rev = denTest (
      { den, ... }:
      {
        imports = [
          shelves
          (env {
            test-hosts = den: [
              (host "x86_64-linux" "igloo" den)
              (host "x86_64-linux" "shelf" den)
            ];
          })
        ];
        den.hosts.x86_64-linux.igloo = { };
        den.policies.test-cross =
          { host, ... }:
          lib.optional (host.name == "igloo") (
            den.lib.policy.resolve.to "host" { host = den.hosts.aarch64-linux.shelf; }
          );
        den.schema.host.includes = [ den.policies.test-cross ];
        expr = walked den;
        expectedError = refused "host" "shelf";
      }
    );

    # An x86 shelf overriding `system` next to the real arm shelf: still two declarations.
    test-system-override-refused = denTest (
      { den, ... }:
      {
        imports = [
          shelves
          (env {
            test-hosts = den: [
              (host "x86_64-linux" "shelf" den)
              (host "aarch64-linux" "shelf" den)
            ];
          })
        ];
        den.hosts.x86_64-linux.shelf.system = "aarch64-linux";
        expr = walked den;
        expectedError = refused "host" "shelf";
      }
    );

    # The default walk keeps each system's hosts apart: both build, each its own.
    test-per-system-control = denTest (
      { den, config, ... }:
      {
        imports = [ shelves ];
        den.hosts.aarch64-linux.shelf.intoAttr = [
          "nixosConfigurations"
          "shelf-arm"
        ];
        den.default.nixos = {
          boot.loader.grub.enable = false;
          fileSystems."/" = {
            device = "/dev/null";
            fsType = "auto";
          };
        };
        den.aspects.shelf.nixos =
          { host, ... }:
          {
            environment.etc.decl.text = host.system;
          };
        expr = map (n: config.flake.nixosConfigurations.${n}.config.environment.etc.decl.text) [
          "shelf"
          "shelf-arm"
        ];
        expected = [
          "x86_64-linux"
          "aarch64-linux"
        ];
      }
    );

    # One declaration reached twice, from one policy or two, with or without an
    # overridden system: one occurrence, silent.
    test-same-declaration-one-policy = denTest (
      { den, ... }:
      {
        imports = [
          shelves
          (env {
            test-hosts = den: [
              (host "x86_64-linux" "shelf" den)
              (host "x86_64-linux" "shelf" den)
            ];
          })
        ];
        den.hosts.x86_64-linux.shelf.system = "aarch64-linux";
        expr = walked den;
        expected = true;
      }
    );
    test-same-declaration-two-policies = denTest (
      { den, ... }:
      {
        imports = [
          shelves
          (env {
            test-pa = den: [ (host "x86_64-linux" "shelf" den) ];
            test-pb = den: [ (host "x86_64-linux" "shelf" den) ];
          })
        ];
        expr = walked den;
        expected = true;
      }
    );

    # One record in two classes is one declaration.
    test-multi-class-resolve = denTest (
      { den, ... }:
      {
        imports = [
          (env {
            test-hosts = den: [
              (host "x86_64-linux" "igloo" den)
              {
                kind = "host";
                record = den.hosts.x86_64-linux.igloo // {
                  class = "probe";
                };
              }
            ];
          })
        ];
        den.hosts.x86_64-linux.igloo = { };
        expr = walked den;
        expected = true;
      }
    );

    # A hand-built record carries no declaration key: unchecked, as before; the
    # first resolved record keeps the scope.
    test-synthetic-record = denTest (
      { den, ... }:
      {
        imports = [
          shelves
          (env {
            test-hosts = den: [
              (host "x86_64-linux" "shelf" den)
              {
                kind = "host";
                record.name = "shelf";
              }
            ];
          })
        ];
        expr =
          den.__fleet.scopeContexts."environment=prod,host=shelf,system=x86_64-linux".host.system or "none";
        expected = "x86_64-linux";
      }
    );
    # The guards read only the key: a poisoned instantiate and description stay unforced.
    test-guard-forces-nothing = denTest (
      { den, ... }:
      {
        imports = [
          (env {
            test-hosts = den: [
              (host "x86_64-linux" "shelf" den)
              (host "x86_64-linux" "shelf" den)
            ];
          })
        ];
        den.hosts.x86_64-linux.shelf = {
          instantiate = throw "den-test: instantiate forced";
          description = throw "den-test: description forced";
        };
        expr = walked den;
        expected = true;
      }
    );
  };
}
