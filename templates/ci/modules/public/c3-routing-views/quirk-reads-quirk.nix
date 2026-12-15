# A quirk value may read other quirks where it's emitted: it gets that scope's
# own piped view of them, bound like any other Den argument. A cycle between
# quirk values is named before anything is evaluated. Values exposed, collected
# or broadcast still can't read another quirk.
{ denTest, lib, ... }:
let
  cell =
    {
      q1,
      q2,
      stages ? null,
    }:
    check:
    denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.attributes.q1.description = "reads q2";
        den.attributes.q2.description = "read by q1";
        den.policies.piped =
          _: lib.optional (stages != null) (den.lib.policy.pipe.from "q2" (stages den.lib.policy.pipe));
        den.schema.host.includes = [ den.policies.piped ];
        den.aspects.igloo = {
          inherit q1 q2;
          nixos =
            { q1, ... }:
            {
              options.hostSees = lib.mkOption { type = lib.types.raw; };
              config.hostSees = q1;
            };
        };
        expr = igloo.hostSees;
      }
      // check
    );
  cycle = msg: {
    expectedError = {
      type = "ThrownError";
      msg = "read each other in a cycle: ${msg}";
    };
  };
in
{
  flake.tests.quirk-reads-quirk = {
    test-reads-another-quirk = cell {
      q1 = { q2, ... }: builtins.length q2;
      q2 = [
        "x"
        "y"
      ];
    } { expected = [ 2 ]; };

    # q1's value is a list, so its elements join the pool.
    test-reads-the-piped-view =
      cell
        {
          q1 = { q2, ... }: q2;
          q2 = [
            "x"
            "y"
          ];
          stages = pipe: [ (pipe.transform (v: v + "!")) ];
        }
        {
          expected = [
            "x!"
            "y!"
          ];
        };

    test-config-dependent-reads-another-quirk = cell {
      q1 = { q2, config, ... }: "${toString (builtins.length q2)}:${config.networking.hostName}";
      q2 = [ "x" ];
    } { expected = [ "1:nixos" ]; };

    test-cycle-named = cell {
      q1 = { q2, ... }: q2;
      q2 = { q1, ... }: q1;
    } (cycle "q1 → q2 → q1");

    test-self-cycle-named = cell {
      q1 = { q1, ... }: q1;
      q2 = [ ];
    } (cycle "q1 → q1");

    # Known limit: reading only part of a pool (its length) doesn't get past a
    # cyclic element; the cycle is still named.
    test-partial-read-of-cyclic-pool = cell {
      q1 = { q2, ... }: builtins.length q2;
      q2 = [
        ({ q1, ... }: q1)
        "y"
      ];
    } (cycle "q1 → q2 → q1");

    # Exposed upward, a value still can't read another quirk.
    test-exposed-value-still-refused = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q1.description = "reads q2";
        den.attributes.q2.description = "read by q1";
        den.policies.ex = { user, ... }: [ (den.lib.policy.pipe.from "q1" [ den.lib.policy.pipe.expose ]) ];
        den.schema.user.includes = [ den.policies.ex ];
        den.aspects.tux = {
          q2 = [ "u" ];
          q1 = { q2, ... }: q2;
        };
        den.aspects.igloo.nixos =
          { q1, ... }:
          {
            options.hostSees = lib.mkOption { type = lib.types.raw; };
            config.hostSees = q1;
          };
        expr = igloo.hostSees;
        expectedError = {
          type = "ThrownError";
          msg = "takes den\\.attributes\\.q2 as an argument";
        };
      }
    );
  };
}
