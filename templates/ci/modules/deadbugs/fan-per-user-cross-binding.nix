# Regression: per-user content reached through a fan over two users gave one
# user the other user's content. Under a `{ user, ... }:` parent, a named
# `{ user, ... }:` child reached tux with pingu's payload and lost tux's own;
# a fanned aspect whose module also takes `{ host, ... }` forwarded both
# users' content to each user.
{ denTest, lib, ... }:
let
  # Each payload names its owner twice: in the host class under that user's
  # own name, and in a custom class forwarded into that user's home. A crossed
  # binding shows as a missing payload or a payload with the wrong owner.
  groups = tag: user: { users.users.${user.name}.extraGroups = [ "${tag}-${user.name}" ]; };
  aliases = tag: user: { shellAliases."${tag}-${user.name}" = "x"; };
  payload = tag: user: {
    nixos = groups tag user;
    myshell = aliases tag user;
  };
  # The same payload, with each class module also taking `host`.
  mixedPayload = tag: user: {
    nixos = { host, ... }: groups tag user;
    myshell = { host, ... }: aliases tag user;
  };
  shellClass =
    den:
    { class, aspect-chain }:
    den._.forward {
      each = lib.singleton class;
      fromClass = _: "myshell";
      intoClass = _: "homeManager";
      intoPath = _: [
        "programs"
        "bash"
      ];
      fromAspect = _: lib.last aspect-chain;
      guard = { options, ... }: options ? programs.bash;
    };
  sorted = lib.sort (a: b: a < b);
  ours = builtins.filter (g: builtins.match "(nm|cl|mx|rv)-.*" g != null);
  read = igloo: name: {
    nixos = sorted (ours igloo.users.users.${name}.extraGroups);
    home = sorted (ours (lib.attrNames igloo.home-manager.users.${name}.programs.bash.shellAliases));
  };
  cell =
    {
      children,
      tags,
      fan ? true,
    }:
    denTest (
      { den, igloo, ... }:
      let
        own = name: sorted (map (t: "${t}-${name}") tags);
      in
      {
        den.default.includes = [ (shellClass den) ];
        den.hosts.x86_64-linux.igloo.users = {
          tux = { };
          pingu = { };
        };
        den.aspects.named = { user, ... }: payload "nm" user;
        den.aspects.mixed = { user, ... }: mixedPayload "mx" user;
        den.aspects.par =
          if fan then
            { user, ... }:
            {
              includes = children den;
            }
          else
            { includes = children den; };
        den.aspects.igloo.includes = [ den.aspects.par ];
        expr = {
          tux = read igloo "tux";
          pingu = read igloo "pingu";
        };
        expected = {
          tux = {
            nixos = own "tux";
            home = own "tux";
          };
          pingu = {
            nixos = own "pingu";
            home = own "pingu";
          };
        };
      }
    );
  both = [
    "nm"
    "mx"
  ];
  # A child taking only args the user fan did not bind is the same for every
  # user: exactly one copy, read through a list option so a repeat shows.
  once =
    child: expected:
    denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users = {
          tux = { };
          pingu = { };
        };
        den.aspects.child = child;
        den.aspects.par =
          { user, ... }:
          {
            includes = [ den.aspects.child ];
          };
        den.aspects.igloo.includes = [ den.aspects.par ];
        expr = builtins.filter (lib.hasPrefix "once-") igloo.boot.kernelParams;
        expected = [ expected ];
      }
    );
  # Inside one user's fan branch, an aspect applied to the OTHER user: the
  # explicit binding is innermost, so the content belongs to that user.
  explicit =
    { forward }:
    denTest (
      { den, igloo, ... }:
      {
        den.default.includes = lib.optional forward (
          { class, aspect-chain }:
          den._.forward {
            each = lib.singleton class;
            fromClass = _: "reviewclass";
            intoClass = _: "homeManager";
            intoPath = _: [
              "programs"
              "bash"
            ];
            fromAspect = _: lib.last aspect-chain;
            guard = { options, ... }: options ? programs.bash;
          }
        );
        den.hosts.x86_64-linux.igloo.users = {
          tux = { };
          pingu = { };
        };
        den.aspects.review =
          { user, ... }:
          {
            reviewclass =
              { user, ... }:
              {
                shellAliases.review = user.name;
              };
            nixos =
              { user, ... }:
              {
                users.users.${user.name}.extraGroups = [ "rv-${user.name}" ];
              };
          };
        den.aspects.par =
          { host, user, ... }:
          {
            includes = lib.optional (user.name == "tux") (den.aspects.review { user = host.users.pingu; });
          };
        # Unrelated shared content, so the forward always collects something.
        den.aspects.igloo.reviewclass.shellAliases.shared = "s";
        den.aspects.igloo.includes = [ den.aspects.par ];
        expr =
          if forward then
            {
              tux = igloo.home-manager.users.tux.programs.bash.shellAliases.review or null;
              pingu = igloo.home-manager.users.pingu.programs.bash.shellAliases.review or null;
            }
          else
            {
              tux = ours igloo.users.users.tux.extraGroups or [ ];
              pingu = ours igloo.users.users.pingu.extraGroups or [ ];
            };
        expected =
          if forward then
            {
              tux = null;
              pingu = "pingu";
            }
          else
            {
              tux = [ ];
              pingu = [ "rv-pingu" ];
            };
      }
    );
in
{
  flake.tests.fan-per-user-cross-binding = {
    test-explicit-other-user-forwarded = explicit { forward = true; };
    # Control: the same explicit binding, no forward.
    test-explicit-other-user = explicit { forward = false; };
    test-named = cell {
      tags = [ "nm" ];
      children = den: [ den.aspects.named ];
    };
    # The same child written inline, as a `{ user, ... }:` function.
    test-inline-user-child = cell {
      tags = [ "nm" ];
      children = _: [ ({ user, ... }: payload "nm" user) ];
    };
    test-mixed = cell {
      tags = [ "mx" ];
      children = den: [ den.aspects.mixed ];
    };
    # Both children, in both orders.
    test-named-then-mixed = cell {
      tags = both;
      children = den: [
        den.aspects.named
        den.aspects.mixed
      ];
    };
    test-mixed-then-named = cell {
      tags = both;
      children = den: [
        den.aspects.mixed
        den.aspects.named
      ];
    };
    test-host-child-once = once (
      { host, ... }:
      {
        nixos.boot.kernelParams = [ "once-${host.name}" ];
      }
    ) "once-igloo";
    test-class-child-once = once (
      { class, ... }:
      {
        nixos.boot.kernelParams = [ "once-${class}" ];
      }
    ) "once-nixos";
    # Controls: the same children with no fanned parent.
    test-no-fan = cell {
      tags = [ "nm" ];
      fan = false;
      children = den: [ den.aspects.named ];
    };
    test-no-fan-mixed = cell {
      tags = [ "mx" ];
      fan = false;
      children = den: [ den.aspects.mixed ];
    };
  };
}
