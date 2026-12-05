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
  ours = builtins.filter (g: builtins.match "(nm|cl|mx)-.*" g != null);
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
in
{
  flake.tests.fan-per-user-cross-binding = {
    test-named = cell {
      tags = [ "nm" ];
      children = den: [ den.aspects.named ];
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
