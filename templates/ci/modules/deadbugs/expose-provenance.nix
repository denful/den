# A user-side pipe that exposes its values up to the host: `withProvenance`
# was skipped silently on that path, so the host got bare values and couldn't
# tell whose they were. It now delivers { value; source; } records. `collect`
# and `collectAll` have no meaning there and are refused.
{ denTest, lib, ... }:
let
  base =
    stages:
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users = {
        alice = { };
        bob = { };
      };
      den.quirks.preserveHome.description = "Home directories to keep";
      den.aspects.alice.preserveHome = [ ".ssh" ];
      den.policies.expose-preserve-home =
        { user, ... }: [ (den.lib.policy.pipe.from "preserveHome" (stages den.lib.policy.pipe)) ];
      den.schema.user.includes = [ den.policies.expose-preserve-home ];
      den.aspects.igloo.nixos =
        { preserveHome, ... }:
        {
          options.preserved = lib.mkOption { type = lib.types.raw; };
          config.preserved = preserveHome;
        };
    };
  cell =
    stages: read: outcome:
    denTest (
      { igloo, ... }:
      {
        imports = [ (base stages) ];
        expr = read igloo.preserved;
      }
      // outcome
    );
in
{
  flake.tests.expose-provenance = {
    test-per-user-by-source =
      cell
        (pipe: [
          pipe.withProvenance
          pipe.expose
        ])
        (entries: lib.mapAttrs (_: es: map (e: e.value) es) (lib.groupBy (e: e.source.user.name) entries))
        {
          expected = {
            alice = [ ".ssh" ];
          };
        };

    test-bare-expose-unchanged = cell (pipe: [ pipe.expose ]) (entries: entries) {
      expected = [ ".ssh" ];
    };

    test-collect-in-expose-refused =
      cell
        (pipe: [
          (pipe.collect ({ user, ... }: true))
          pipe.expose
        ])
        (entries: builtins.deepSeq entries entries)
        {
          expectedError = {
            type = "ThrownError";
            msg = "`pipe.collect` in a pipe that exposes";
          };
        };

    test-collect-all-in-expose-refused =
      cell
        (pipe: [
          (pipe.collectAll ({ user, ... }: true))
          pipe.expose
        ])
        (entries: builtins.deepSeq entries entries)
        {
          expectedError = {
            type = "ThrownError";
            msg = "`pipe.collectAll` in a pipe that exposes";
          };
        };
  };
}
