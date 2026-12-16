# In-context hasAspect through a route into a root: a routed location counts
# through the include chain it was emitted under at the route's source, read
# under its name there, and no other scope's chain for a location of the same
# name counts. tux routes the custom class `extra` into igloo's nixos
# (`path = [ ]`, so the landing admits it from another entity), and igloo
# accepts only tux; pingu reaches `shared` through `launcher` but routes nothing.
{ denTest, lib, ... }:
let
  setup =
    { sharedNixos }:
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users = {
        tux = { };
        pingu = { };
      };
      den.classes.extra.description = "a user-authored class routed into the host";
      den.policies.tux-extra-to-host =
        { host, user, ... }:
        lib.optional (user.name == "tux") (
          den.lib.policy.route {
            fromClass = "extra";
            intoClass = host.class;
            path = [ ];
          }
        );
      den.schema.user.includes = [ den.policies.tux-extra-to-host ];

      den.aspects.shared = {
        extra.environment.etc."shared-extra".text = "yes";
      }
      // lib.optionalAttrs sharedNixos {
        # The same location name in pingu's scope, under pingu's chain.
        nixos.environment.etc."shared-nixos".text = "yes";
      };
      den.aspects.role.includes = [ den.aspects.shared ];
      den.aspects.launcher = {
        includes = [ den.aspects.shared ];
        nixos.environment.etc."launcher".text = "yes";
      };
      den.aspects.tux.includes = [ den.aspects.role ];
      den.aspects.pingu.includes = [ den.aspects.launcher ];

      den.aspects.igloo.includes = [ (den.batteries.user-aspects { users = [ "tux" ]; }) ];
      den.aspects.igloo.nixos =
        { host, ... }:
        {
          options.hostHas = lib.mkOption { type = lib.types.raw; };
          config.hostHas = {
            role = host.hasAspect den.aspects.role;
            launcher = host.hasAspect den.aspects.launcher;
          };
        };
    };
  read = igloo: {
    inherit (igloo.hostHas) role launcher;
    routedLanded = igloo.environment.etc ? "shared-extra";
    launcherLanded = igloo.environment.etc ? "launcher";
  };
in
{
  flake.tests.hasaspect-route-chains = {
    # pingu's `nixos@shared` (chain: pingu, launcher, shared) never lands; the
    # routed copy's own chain (tux, role, shared) does.
    test-other-entity-chain-ignored = denTest (
      { igloo, ... }:
      {
        imports = [ (setup { sharedNixos = true; }) ];
        expr = read igloo;
        expected = {
          role = true;
          launcher = false;
          routedLanded = true;
          launcherLanded = false;
        };
      }
    );

    # `shared` has content only in `extra`, so its chain is kept under
    # `extra@shared` at tux's scope: only a lookup under the source name finds
    # it, not one under the routed `nixos@shared`.
    test-class-changing-route = denTest (
      { igloo, ... }:
      {
        imports = [ (setup { sharedNixos = false; }) ];
        expr = read igloo;
        expected = {
          role = true;
          launcher = false;
          routedLanded = true;
          launcherLanded = false;
        };
      }
    );
  };
}
