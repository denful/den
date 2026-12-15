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
