# Regression: a policy that reached a scope only through late dispatch (a
# policy included by a host aspect, firing at its users after their own
# dispatch) had its `resolve` effects silently dropped, both `resolve.to` and
# context-only `resolve`. Late dispatch now refuses them; the same policy
# registered on `den.schema.<kind>.includes` still resolves.
{ denTest, lib, ... }:
let
  base =
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.hosts.x86_64-linux.igloo.users.pingu = { };
      den.attributes.lr-items.description = "items";
      den.aspects.tux.lr-items = [
        { n = "a"; }
        { n = "b"; }
      ];
      den.aspects.pingu.lr-items = [ { n = "c"; } ];
      den.aspects.igloo.nixos =
        { lr-items, ... }:
        {
          boot.kernelParams = map (i: "lr-${i.n}") lr-items;
        };
      # A child kind whose own policy exposes the user's items: a reached
      # `resolve.to "lr-kind"` shows as tux's items alone.
      den.schema.lr-kind.includes = [ den.policies.lr-kexp ];
      den.policies.lr-kexp =
        { host, user, ... }: [ (den.lib.policy.pipe.from "lr-items" [ den.lib.policy.pipe.expose ]) ];
      # Context read by an item-contributing aspect of tux: a reached
      # context-only `resolve` shows as lr-flag-on.
      den.aspects.lr-flagged =
        { lrFlag, ... }:
        {
          lr-items = [ { n = "flag-${lrFlag}"; } ];
        };
      den.aspects.tux.includes = [ den.aspects.lr-flagged ];
    };

  # late: on the host aspect's includes (reaches users only by late dispatch);
  # direct: on the user schema.
  cell =
    where: effects: extra: expectation:
    denTest (
      { den, igloo, ... }@args:
      {
        imports = [
          (base args)
          (extra args)
        ];
        den.policies.lr = { host, user, ... }: effects den user;
        den.aspects.igloo.includes = lib.optional (where == "late") den.policies.lr;
        den.schema.user.includes = lib.optional (where == "direct") den.policies.lr;
        expr = lib.sort lib.lessThan (builtins.filter (lib.hasPrefix "lr-") igloo.boot.kernelParams);
      }
      // expectation igloo
    );

  none = _: { };
  # Exposes every user's items to the host, independent of the policy under test.
  exposeAll =
    { den, ... }:
    {
      den.policies.lr-ex =
        { host, user, ... }: [ (den.lib.policy.pipe.from "lr-items" [ den.lib.policy.pipe.expose ]) ];
      den.schema.user.includes = [ den.policies.lr-ex ];
    };

  forTux = user: effs: lib.optionals (user.name == "tux") effs;
  resolveTo = den: user: forTux user [ (den.lib.policy.resolve.to "lr-kind" { inherit user; }) ];
  resolveCtx = den: user: forTux user [ (den.lib.policy.resolve { lrFlag = "on"; }) ];
  withInclude =
    effs: den: user:
    effs den user ++ [ (den.lib.policy.include { nixos.boot.kernelParams = [ "lr-incl" ]; }) ];
  withPipe =
    effs: den: user:
    effs den user ++ [ (den.lib.policy.pipe.from "lr-items" [ den.lib.policy.pipe.expose ]) ];
  include = withInclude (_: _: [ ]);
  pipe = withPipe (_: _: [ ]);

  refused = _: {
    expectedError = {
      type = "ThrownError";
      msg = "den: policy 'lr' returned a resolve effect at scope 'host=igloo,system=x86_64-linux,user=tux'.*late dispatch.*den\\.schema\\.user\\.includes";
    };
  };
  is = expected: _: { inherit expected; };
  # Evaluates without error; what a pipe-only late policy delivers is #836's.
  evaluates = igloo: {
    expr = builtins.deepSeq igloo.boot.kernelParams true;
    expected = true;
  };
in
{
  flake.tests.late-resolve-refused = {
    test-late-resolve-to = cell "late" resolveTo none refused;
    test-late-resolve-ctx = cell "late" resolveCtx none refused;
    test-late-resolve-to-with-include = cell "late" (withInclude resolveTo) none refused;
    test-late-resolve-ctx-with-include = cell "late" (withInclude resolveCtx) none refused;
    test-late-resolve-to-with-pipe = cell "late" (withPipe resolveTo) none refused;
    test-late-resolve-ctx-with-pipe = cell "late" (withPipe resolveCtx) none refused;

    test-direct-resolve-to = cell "direct" resolveTo none (is [
      "lr-a"
      "lr-b"
    ]);
    test-direct-resolve-ctx = cell "direct" resolveCtx exposeAll (is [
      "lr-a"
      "lr-b"
      "lr-c"
      "lr-flag-on"
    ]);

    test-late-include = cell "late" include none (is [
      "lr-incl"
      "lr-incl"
    ]);
    test-late-pipe = cell "late" pipe none evaluates;
    test-late-pipe-with-include = cell "late" (withPipe include) none (is [
      "lr-a"
      "lr-b"
      "lr-c"
      "lr-incl"
      "lr-incl"
    ]);
  };
}
