# In-context hasAspect through a `path = [ ]` route into the host (#906): a
# route appends its content to its target scope, the source's own unless a
# `receiver` names another, and that content lands in the host only when the
# host's merge walks that scope. A user's scope is walked only when the host
# accepts the user (user-aspects), so a route from a user the host doesn't
# accept lands nothing and must not count; one whose receiver is the host
# lands and counts either way.
{ denTest, lib, ... }:
let
  route =
    den: host: extra:
    den.lib.policy.route (
      {
        fromClass = "extra";
        intoClass = host.class;
        path = [ ];
      }
      // extra
    );

  setup =
    {
      accepted ? [ ],
      toHost ? false,
      pingu ? false,
      hostRoutes ? false,
    }:
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users = {
        tux = { };
      }
      // lib.optionalAttrs pingu { pingu = { }; };
      den.classes.extra.description = "a user-authored class routed into the host";

      # Each user routes its `extra` content into the host's class; with
      # `toHost` the host is the route's receiver, so it appends there.
      den.policies.extra-to-host =
        { host, ... }: [ (route den host (lib.optionalAttrs toHost { receiver = host; })) ];
      den.schema.user.includes = lib.optional (!hostRoutes) den.policies.extra-to-host;

      # The host routes its own `extra` content.
      den.policies.host-extra = { host, ... }: lib.optional hostRoutes (route den host { });
      den.schema.host.includes = [ den.policies.host-extra ];

      den.aspects.shared.extra.environment.etc."shared-extra".text = "yes";
      den.aspects.other.extra.environment.etc."other-extra".text = "yes";
      den.aspects.tux.includes = [ den.aspects.shared ];
      den.aspects.pingu.includes = [ den.aspects.other ];

      den.aspects.igloo.includes =
        lib.optional (accepted != [ ]) (den.batteries.user-aspects { users = accepted; })
        ++ lib.optional hostRoutes den.aspects.shared;
      den.aspects.igloo.nixos =
        { host, ... }:
        {
          options.hostHas = lib.mkOption { type = lib.types.raw; };
          config.hostHas = {
            shared = host.hasAspect den.aspects.shared;
            other = host.hasAspect den.aspects.other;
          };
        };
    };

  read = igloo: {
    inContext = igloo.hostHas.shared;
    landed = igloo.environment.etc ? "shared-extra";
  };
in
{
  flake.tests.hasaspect-unaccepted-route = {
    # igloo doesn't accept tux: the route's content stays in tux's scope.
    test-not-accepted = denTest (
      { igloo, ... }:
      {
        imports = [ (setup { }) ];
        expr = read igloo;
        expected = {
          inContext = false;
          landed = false;
        };
      }
    );

    # Control: igloo accepts tux, so the routed content lands and counts.
    test-accepted = denTest (
      { igloo, ... }:
      {
        imports = [ (setup { accepted = [ "tux" ]; }) ];
        expr = read igloo;
        expected = {
          inContext = true;
          landed = true;
        };
      }
    );

    # The host is the route's receiver: the content appends to igloo's own
    # scope, so it lands and counts without igloo accepting tux.
    test-receiver-host = denTest (
      { igloo, ... }:
      {
        imports = [ (setup { toHost = true; }) ];
        expr = read igloo;
        expected = {
          inContext = true;
          landed = true;
        };
      }
    );

    # igloo accepts tux but not pingu: only tux's routed aspect counts.
    test-one-user-accepted = denTest (
      { igloo, ... }:
      {
        imports = [
          (setup {
            accepted = [ "tux" ];
            pingu = true;
          })
        ];
        expr = igloo.hostHas // {
          sharedLanded = igloo.environment.etc ? "shared-extra";
          otherLanded = igloo.environment.etc ? "other-extra";
        };
        expected = {
          shared = true;
          other = false;
          sharedLanded = true;
          otherLanded = false;
        };
      }
    );

    # The host's own route needs no acceptance: its source is the host.
    test-host-own-route = denTest (
      { igloo, ... }:
      {
        imports = [ (setup { hostRoutes = true; }) ];
        expr = read igloo;
        expected = {
          inContext = true;
          landed = true;
        };
      }
    );
  };
}
