# An entity kind resolved without its record bound under the kind's own name
# opened a scope where nothing could bind it, so its aspects were silently
# inert. It is refused with the binding to write instead.
{ denTest, lib, ... }:
let
  petKind =
    bindings:
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.schema.pet = {
        isEntity = true;
        parent = "host";
      };
      den.policies.to-pet =
        { host, ... }:
        lib.optional (host.name == "igloo") (
          den.lib.policy.resolve.to "pet" (bindings {
            name = "rex";
          })
        );
      den.schema.host.includes = [ den.policies.to-pet ];
      den.schema.pet.includes = [
        (
          { pet, ... }:
          {
            nixos.environment.etc."pet".text = pet.name;
          }
        )
      ];
    };
in
{
  flake.tests.entity-resolve-needs-own-binding = {
    test-own-binding-resolves = denTest (
      { igloo, ... }:
      {
        imports = [
          (petKind (pet: {
            inherit pet;
          }))
        ];
        expr = igloo.environment.etc."pet".text;
        expected = "rex";
      }
    );

    test-other-binding-refused = denTest (
      { igloo, ... }:
      {
        imports = [
          (petKind (pet: {
            animal = pet;
          }))
        ];
        expr = igloo.environment.etc ? "pet";
        expectedError = {
          type = "ThrownError";
          msg = "needs the pet itself";
        };
      }
    );

    test-user-under-other-name-refused = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.policies.users-as-members =
          { host, ... }:
          map (user: den.lib.policy.resolve.to "user" { member = user; }) (builtins.attrValues host.users);
        den.schema.host.includes = [ den.policies.users-as-members ];
        expr = igloo.networking.hostName;
        expectedError = {
          type = "ThrownError";
          msg = "needs the user itself";
        };
      }
    );

    # A kind that isn't an entity (the microvm template's microvm-host) binds
    # its parent's record and shares its scope, as before.
    test-non-entity-kind-unaffected = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.policies.to-pushed = { host, ... }: [ (den.lib.policy.resolve.to "pushed" { inherit host; }) ];
        den.schema.host.includes = [ den.policies.to-pushed ];
        den.schema.pushed.includes = [ { nixos.environment.etc."pushed".text = "yes"; } ];
        expr = igloo.environment.etc."pushed".text;
        expected = "yes";
      }
    );
  };
}
