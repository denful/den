# A route moves class content; a quirk's values never travel that way, so a
# route naming a registered quirk did nothing. It is refused at registration,
# for `route` and for a class-source `deliver` alike, pointing to the channels
# that do carry quirk values.
{ denTest, lib, ... }:
let
  base =
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users = {
        alice = { };
        bob = { };
      };
      den.attributes.q.description = "probe quirk";
      den.aspects.alice.q = [ "from-alice" ];
      den.aspects.bob.q = [ "from-bob" ];
    };
  # A policy on alice that lowers to a route.
  routeVia =
    mkEffect:
    { den, ... }:
    {
      den.policies.alice-route =
        { host, user, ... }: lib.optional (user.name == "alice") (mkEffect den host);
      den.schema.user.includes = [ den.policies.alice-route ];
    };
  refused =
    mkEffect:
    denTest (
      { igloo, ... }:
      {
        imports = [
          base
          (routeVia mkEffect)
        ];
        expr = igloo.environment.etc ? "anything";
        expectedError = {
          type = "ThrownError";
          msg = "names den\\.attributes\\.q\\.";
        };
      }
    );
  hostReads =
    { den, ... }:
    {
      den.aspects.igloo.nixos =
        { q, ... }:
        {
          options.hostSees = lib.mkOption { type = lib.types.raw; };
          config.hostSees = q;
        };
    };
in
{
  flake.tests.quirk-route-refused = {
    test-route-from-quirk = refused (
      den: host:
      den.lib.policy.route {
        fromClass = "q";
        intoClass = "nixos";
        receiver = host;
      }
    );

    test-deliver-from-quirk = refused (
      den: host:
      den.lib.policy.deliver {
        from = "q";
        to = "nixos";
      }
    );

    test-route-into-quirk = refused (
      den: host:
      den.lib.policy.route {
        fromClass = "nixos";
        intoClass = "q";
        receiver = host;
      }
    );

    # An ordinary class with no content: the route is accepted and lands nothing.
    test-empty-ordinary-class-route = denTest (
      { igloo, ... }:
      {
        imports = [
          base
          (routeVia (
            den: host:
            den.lib.policy.route {
              fromClass = "extra";
              intoClass = "nixos";
              receiver = host;
            }
          ))
        ];
        expr = igloo.environment.etc ? "extra";
        expected = false;
      }
    );

    # An ordinary class transfer still delivers.
    test-ordinary-class-transfer = denTest (
      { den, igloo, ... }:
      {
        imports = [
          base
          (routeVia (
            den: host:
            den.lib.policy.route {
              fromClass = "extra";
              intoClass = "nixos";
              receiver = host;
            }
          ))
        ];
        den.aspects.alice.extra.environment.etc."extra".text = "alice";
        expr = igloo.environment.etc."extra".text;
        expected = "alice";
      }
    );

    # The channel that carries quirk values: alice exposes hers, bob doesn't.
    test-expose-marked-user-only = denTest (
      { den, igloo, ... }:
      {
        imports = [
          base
          hostReads
        ];
        den.policies.alice-expose =
          { user, ... }:
          lib.optional (user.name == "alice") (den.lib.policy.pipe.from "q" [ den.lib.policy.pipe.expose ]);
        den.schema.user.includes = [ den.policies.alice-expose ];
        expr = igloo.hostSees;
        expected = [ "from-alice" ];
      }
    );

    # Not a transfer: alice's own host-class module, accepted into the host,
    # reads alice's quirk where it was emitted.
    test-user-module-reads-own-quirk = denTest (
      { den, igloo, ... }:
      {
        imports = [ base ];
        den.aspects.igloo.includes = [ (den.batteries.user-aspects { users = [ "alice" ]; }) ];
        den.aspects.alice.nixos =
          { q, ... }:
          {
            options.aliceSees = lib.mkOption { type = lib.types.raw; };
            config.aliceSees = q;
          };
        expr = igloo.aliceSees;
        expected = [ "from-alice" ];
      }
    );
  };
}
