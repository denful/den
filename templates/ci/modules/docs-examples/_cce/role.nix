{ den, lib, ... }:
let
  roleClass =
    { host, user }:
    den.batteries.forward {
      each = lib.intersectLists (host.roles or [ ]) (user.roles or [ ]);
      fromClass = lib.id;
      intoClass = _: host.class;
      intoPath = _: [ ];
      fromAspect = _: den.lib.resolveEntity "user" { inherit host user; };
      receiver = host;
    };
in
{
  den.schema.user.includes = [ roleClass ];

  den.hosts.x86_64-linux.igloo = {
    roles = [
      "devops"
      "gaming"
    ];
    users = {
      alice.roles = [ "gaming" ];
      bob.roles = [ "devops" ];
    };
  };

  den.aspects.alice = {
    # applied: igloo and alice share the gaming role
    gaming =
      { pkgs, ... }:
      {
        programs.steam.enable = true;
      };

    # not applied: alice doesn't have the devops role
    devops =
      { pkgs, ... }:
      {
        virtualisation.podman.enable = true;
      };
  };
}
