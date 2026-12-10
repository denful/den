# `resolve.withIncludes` whose bindings open no entity scope (empty, or only
# enrichment keys) dropped its includes silently: they have no entity to go
# to. It is refused, pointing at `policy.include` for the firing scope.
{ denTest, ... }:
let
  mark = {
    nixos.environment.etc."marked".text = "yes";
  };
  withBindings =
    bindings: includes:
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.schema.pet = {
        isEntity = true;
        parent = "host";
      };
      den.policies.carry =
        { host, ... }: [ (den.lib.policy.resolve.withIncludes includes (bindings host)) ];
      den.schema.host.includes = [ den.policies.carry ];
    };
in
{
  flake.tests.resolve-includes-need-entity = {
    test-empty-bindings-refused = denTest (
      { igloo, ... }:
      {
        imports = [ (withBindings (_: { }) [ mark ]) ];
        expr = igloo.environment.etc ? "marked";
        expectedError = {
          type = "ThrownError";
          msg = "policy `carry` returns `resolve.withIncludes`";
        };
      }
    );

    test-enrichment-only-refused = denTest (
      { igloo, ... }:
      {
        imports = [ (withBindings (_: { flavour = "plain"; }) [ mark ]) ];
        expr = igloo.environment.etc ? "marked";
        expectedError = {
          type = "ThrownError";
          msg = "policy `carry` returns `resolve.withIncludes`";
        };
      }
    );

    test-entity-binding-delivers = denTest (
      { igloo, ... }:
      {
        imports = [ (withBindings (_: { pet.name = "rex"; }) [ mark ]) ];
        expr = igloo.environment.etc."marked".text or null;
        expected = "yes";
      }
    );

    test-empty-without-includes-is-noop = denTest (
      { igloo, ... }:
      {
        imports = [ (withBindings (_: { }) [ ]) ];
        expr = igloo.environment.etc ? "marked";
        expected = false;
      }
    );
  };
}
