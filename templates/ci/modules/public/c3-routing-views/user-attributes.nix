# den.batteries.user-attributes: a host takes its users' quirk values, carried up
# by pipe.expose so the host's own pipe decides their shape.
{ denTest, lib, ... }:
let
  base =
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users = {
        tux = { };
        pingu = { };
      };
      den.attributes.a.description = "quirk a";
      den.attributes.b.description = "quirk b";
      den.aspects.igloo = {
        a = [ "host-a" ];
        nixos =
          { a, b, ... }:
          {
            options.seen = lib.mkOption { type = lib.types.raw; };
            config.seen = {
              a = lib.sort (x: y: x < y) a;
              b = lib.sort (x: y: x < y) b;
            };
          };
      };
      den.aspects.tux = {
        a = [ "tux-a" ];
        b = [ "tux-b" ];
      };
      den.aspects.pingu.a = [ "pingu-a" ];
    };
  cell =
    extra: outcome:
    denTest (
      { igloo, ... }:
      {
        imports = [
          base
          extra
        ];
        expr = igloo.seen;
      }
      // outcome
    );
  hostIncludes =
    battery:
    { den, ... }:
    {
      den.aspects.igloo.includes = [ (battery den) ];
    };
in
{
  flake.tests.user-attributes = {
    test-every-quirk-every-user = cell (hostIncludes (den: den.batteries.user-attributes)) {
      expected = {
        a = [
          "host-a"
          "pingu-a"
          "tux-a"
        ];
        b = [ "tux-b" ];
      };
    };

    test-named-attributes =
      cell (hostIncludes (den: den.batteries.user-attributes { attributes = [ "a" ]; }))
        {
          expected = {
            a = [
              "host-a"
              "pingu-a"
              "tux-a"
            ];
            b = [ ];
          };
        };

    test-named-users = cell (hostIncludes (den: den.batteries.user-attributes { users = [ "tux" ]; })) {
      expected = {
        a = [
          "host-a"
          "tux-a"
        ];
        b = [ "tux-b" ];
      };
    };

    # The host's own withProvenance reads where each value came from.
    test-sources-with-provenance = denTest (
      { den, igloo, ... }:
      {
        imports = [ base ];
        den.aspects.igloo.includes = [ den.batteries.user-attributes ];
        den.policies.host-a =
          { host, ... }: [ (den.lib.policy.pipe.from "a" [ den.lib.policy.pipe.withProvenance ]) ];
        den.schema.host.includes = [ den.policies.host-a ];
        den.aspects.igloo.nixos =
          { a, ... }:
          {
            options.sources = lib.mkOption { type = lib.types.raw; };
            config.sources = lib.listToAttrs (
              map (e: lib.nameValuePair e.value (e.source.user.name or "host")) a
            );
          };
        expr = igloo.sources;
        expected = {
          host-a = "host";
          tux-a = "tux";
          pingu-a = "pingu";
        };
      }
    );

    # A user that already exposes the quirk the same way: delivered once.
    test-user-already-exposes-bare =
      cell
        (
          { den, ... }:
          {
            den.aspects.igloo.includes = [ den.batteries.user-attributes ];
            den.policies.own-expose =
              { user, ... }: [ (den.lib.policy.pipe.from "a" [ den.lib.policy.pipe.expose ]) ];
            den.schema.user.includes = [ den.policies.own-expose ];
          }
        )
        {
          expected = {
            a = [
              "host-a"
              "pingu-a"
              "tux-a"
            ];
            b = [ "tux-b" ];
          };
        };

    # A user that also exposes it with a transform: the transformed values are
    # new results and deliver beside the battery's.
    test-user-exposes-with-transform =
      cell
        (
          { den, ... }:
          {
            den.aspects.igloo.includes = [ den.batteries.user-attributes ];
            den.policies.own-expose =
              { user, ... }:
              [
                (den.lib.policy.pipe.from "a" [
                  (den.lib.policy.pipe.transform (v: "${v}!"))
                  den.lib.policy.pipe.expose
                ])
              ];
            den.schema.user.includes = [ den.policies.own-expose ];
          }
        )
        {
          expected = {
            a = [
              "host-a"
              "pingu-a"
              "pingu-a!"
              "tux-a"
              "tux-a!"
            ];
            b = [ "tux-b" ];
          };
        };

    test-unregistered-quirk-refused =
      cell (hostIncludes (den: den.batteries.user-attributes { attributes = [ "nope" ]; }))
        {
          expectedError = {
            type = "ThrownError";
            msg = "`nope` isn't a registered Den attribute";
          };
        };

    test-admits-deny =
      cell
        (
          { den, ... }:
          {
            den.aspects.igloo.includes = [ den.batteries.user-attributes ];
            den.aspects.igloo.admits.deny = [ den.batteries.user-attributes ];
          }
        )
        {
          expected = {
            a = [ "host-a" ];
            b = [ ];
          };
        };

    test-admits-default-deny-refused =
      cell
        (
          { den, ... }:
          {
            den.aspects.igloo.includes = [ den.batteries.user-attributes ];
            den.aspects.igloo.admits.default = "deny";
          }
        )
        {
          expectedError = {
            type = "ThrownError";
            msg = "includes den.batteries.user-attributes but admits.default";
          };
        };

    # Controls: without the battery, and with user-aspects alone, the host
    # sees only its own values.
    test-without-battery = cell { } {
      expected = {
        a = [ "host-a" ];
        b = [ ];
      };
    };
    test-user-aspects-alone = cell (hostIncludes (den: den.batteries.user-aspects)) {
      expected = {
        a = [ "host-a" ];
        b = [ ];
      };
    };

    # A host-scope pipe policy naming an attribute hands the host's pool to a
    # user with no values of its own. The battery's user-scope expose policy
    # is the user's own policy on it, so with the battery the user reads its
    # own (empty) pool instead.
    test-battery-ends-host-pool-inheritance = denTest (
      { den, tuxHm, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe";
        den.aspects.igloo.q = "from-igloo";
        den.policies.name-q = { host, ... }: [ (den.lib.policy.pipe.from "q" [ ]) ];
        den.schema.host.includes = [ den.policies.name-q ];
        den.aspects.tux.homeManager =
          { q, lib, ... }:
          {
            options.seenQ = lib.mkOption { type = lib.types.raw; };
            config.seenQ = q;
          };
        den.aspects.igloo.includes = [ den.batteries.user-attributes ];
        expr = tuxHm.seenQ;
        expected = [ ];
      }
    );
    test-host-pool-inherited-without-battery = denTest (
      { den, tuxHm, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe";
        den.aspects.igloo.q = "from-igloo";
        den.policies.name-q = { host, ... }: [ (den.lib.policy.pipe.from "q" [ ]) ];
        den.schema.host.includes = [ den.policies.name-q ];
        den.aspects.tux.homeManager =
          { q, lib, ... }:
          {
            options.seenQ = lib.mkOption { type = lib.types.raw; };
            config.seenQ = q;
          };
        expr = tuxHm.seenQ;
        expected = [ "from-igloo" ];
      }
    );

    test-included-on-user-does-nothing =
      cell
        (
          { den, ... }:
          {
            den.aspects.tux.includes = [ den.batteries.user-attributes ];
          }
        )
        {
          expected = {
            a = [ "host-a" ];
            b = [ ];
          };
        };
  };
}
