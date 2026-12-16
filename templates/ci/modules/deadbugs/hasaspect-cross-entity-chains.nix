# In-context `hasAspect` counts a role through what it includes, using the
# include chain each landed location was emitted under. Those chains are kept
# per scope, but were read across every scope: when another entity reached the
# same location through `launcher`, tux's own `hasAspect launcher` turned true.
{ denTest, lib, ... }:
let
  setup =
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };

      # Content in tux's class, so `homeManager@shared` lands in tux.
      den.aspects.shared.homeManager.home.sessionVariables.SHARED = "yes";

      den.aspects.launcher = {
        includes = [ den.aspects.shared ];
        homeManager.home.sessionVariables.LAUNCHER = "yes";
      };

      den.aspects.tux.includes = [
        den.aspects.shared
        {
          homeManager =
            { user, ... }:
            {
              home.sessionVariables.HAS_LAUNCHER = lib.boolToString (user.hasAspect den.aspects.launcher);
            };
        }
      ];
    };

  # A second entity that includes `launcher`, on tux's host or another one.
  pinguOn =
    host:
    { den, ... }:
    {
      den.hosts.x86_64-linux.${host}.users.pingu = { };
      den.aspects.pingu.includes = [ den.aspects.launcher ];
    };
in
{
  flake.tests.hasaspect-cross-entity-chains = {
    test-alone = denTest (
      { tuxHm, ... }:
      {
        imports = [ setup ];
        expr = tuxHm.home.sessionVariables.HAS_LAUNCHER;
        expected = "false";
      }
    );

    test-other-user-same-host = denTest (
      { tuxHm, ... }:
      {
        imports = [
          setup
          (pinguOn "igloo")
        ];
        expr = {
          inherit (tuxHm.home.sessionVariables) HAS_LAUNCHER;
          delivered = tuxHm.home.sessionVariables ? LAUNCHER;
        };
        expected = {
          HAS_LAUNCHER = "false";
          delivered = false;
        };
      }
    );

    test-other-user-other-host = denTest (
      { tuxHm, ... }:
      {
        imports = [
          setup
          (pinguOn "iceberg")
        ];
        expr = tuxHm.home.sessionVariables.HAS_LAUNCHER;
        expected = "false";
      }
    );

    # Counting through includes still works within the entity's own scope.
    test-own-role-counts = denTest (
      { den, tuxHm, ... }:
      {
        imports = [
          setup
          (pinguOn "igloo")
        ];
        den.aspects.tux.includes = [ den.aspects.launcher ];
        expr = tuxHm.home.sessionVariables.HAS_LAUNCHER;
        expected = "true";
      }
    );

    test-entity-level = denTest (
      { den, ... }:
      {
        imports = [
          setup
          (pinguOn "igloo")
        ];
        expr = den.hosts.x86_64-linux.igloo.users.tux.hasAspect den.aspects.launcher;
        expected = false;
      }
    );
  };
}
