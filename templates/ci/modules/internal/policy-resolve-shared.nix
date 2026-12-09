# policy.resolve.shared was removed: since #475 it behaved exactly as policy.resolve.
{ denTest, lib, ... }:
let
  content = {
    nixos.environment.etc."probe".text = "landed";
  };
  # A kind with its own fields, its instances typed on the host.
  typedPets =
    { den, ... }:
    {
      den.schema.pet = {
        inherits = [ den.schema.conf ];
        parent = "host";
        includes = [ content ];
      };
      den.schema.host =
        { host, ... }:
        {
          options.pets = lib.mkOption {
            default = { };
            type = lib.types.attrsOf (
              den.lib.schema.mkInstanceType {
                extraModules = [ { config._module.args.host = host; } ];
              } den.schema.pet
            );
          };
        };
      den.hosts.x86_64-linux.igloo = {
        users.tux = { };
        pets.rex = { };
      };
    };
in
{
  flake.tests.internal.policy-resolve-shared = {

    # policy.resolve.shared was removed: it never differed from policy.resolve.
    test-shared-removed = denTest (
      { den, ... }:
      {
        expr = den.lib.policy.resolve.shared { user = "tux"; };
        expectedError = {
          type = "ThrownError";
          msg = "`policy.resolve.shared` was removed";
        };
      }
    );

    test-shared-to-removed = denTest (
      { den, ... }:
      {
        expr = den.lib.policy.resolve.shared.to "user" { user = "tux"; };
        expectedError = {
          type = "ThrownError";
          msg = "`policy.resolve.shared` was removed";
        };
      }
    );

    test-shared-with-includes-removed = denTest (
      { den, ... }:
      {
        expr = den.lib.policy.resolve.shared.withIncludes [ ] { user = "tux"; };
        expectedError = {
          type = "ThrownError";
          msg = "`policy.resolve.shared` was removed";
        };
      }
    );

    # What `.shared` promised, sharing the parent's scope, comes from the
    # target kind: a routing kind's content lands in its parent host.
    test-routing-kind-shares-parent-scope = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.relay.includes = [ content ];
        den.policies.to-relay = { host, ... }: [ (den.lib.policy.resolve.to "relay" { inherit host; }) ];
        den.schema.host.includes = [ den.policies.to-relay ];
        expr = igloo.environment.etc."probe".text or "absent";
        expected = "landed";
      }
    );

    # An entity kind's content stays in its own scope.
    test-entity-kind-keeps-own-scope = denTest (
      { den, igloo, ... }@args:
      {
        imports = [ (typedPets args) ];
        den.policies.to-pets =
          { host, ... }: map (pet: den.lib.policy.resolve { inherit pet; }) (lib.attrValues host.pets);
        den.schema.host.includes = [ den.policies.to-pets ];
        expr = igloo.environment.etc."probe".text or "absent";
        expected = "absent";
      }
    );

    # The plain form carries no sharing flag.
    test-resolve-has-no-shared-flag = denTest (
      { den, ... }:
      {
        expr = (den.lib.policy.resolve { user = "tux"; }) ? __shared;
        expected = false;
      }
    );

    # Fan-out: the target kind's aspects resolve with the target's bindings
    # merged over the source's.
    test-fanout-merges-state = denTest (
      { den, funnyNames, ... }:
      {
        den.policies.src-to-tgt =
          {
            v,
            ...
          }:
          [ (den.lib.policy.resolve.to "tgt" { v = "${v}!"; }) ];
        den.schema.src.includes = [
          den.policies.src-to-tgt
          (
            { v }:
            {
              funny.names = [ "src-${v}" ];
            }
          )
        ];
        den.schema.tgt.includes = [
          (
            { v }:
            {
              funny.names = [ "tgt-${v}" ];
            }
          )
        ];
        expr = funnyNames (den.lib.resolveEntity "src" { v = "x"; });
        expected = [
          "src-x"
          "tgt-x!"
        ];
      }
    );

    # Isolated fan-out (default resolve) also produces target aspects.
    # This verifies that plain resolve still works unchanged.
    test-isolated-fanout-still-works = denTest (
      { den, funnyNames, ... }:
      {
        den.policies.src2-to-tgt2 =
          {
            v,
            ...
          }:
          [ (den.lib.policy.resolve.to "tgt2" { v = "${v}!"; }) ];
        den.schema.src2.includes = [
          den.policies.src2-to-tgt2
          (
            { v }:
            {
              funny.names = [ "src2-${v}" ];
            }
          )
        ];
        den.schema.tgt2.includes = [
          (
            { v }:
            {
              funny.names = [ "tgt2-${v}" ];
            }
          )
        ];
        expr = funnyNames (den.lib.resolveEntity "src2" { v = "x"; });
        expected = [
          "src2-x"
          "tgt2-x!"
        ];
      }
    );

  };
}
