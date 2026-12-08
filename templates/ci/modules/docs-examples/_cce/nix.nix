{ den, lib, ... }:
let
  nixClass =
    { user, ... }:
    den.batteries.forward {
      each = [
        "nixos"
        "homeManager"
      ];
      fromClass = _: "nix";
      intoClass = lib.id;
      intoPath = _: [
        "nix"
        "settings"
      ];
      fromAspect = _: user.aspect;
      adaptArgs = lib.id;
    };

  # custom aspect that uses the `nix` class.
  nix-allowed =
    { user, ... }:
    {
      nix.allowed-users = [ user.userName ];
    };
in
{
  # enable class for all users:
  den.schema.user.includes = [ nixClass ];

  # included at users who can fix things with nix.
  den.aspects.tux.includes = [ nix-allowed ];

  # the nixos half is user-scope content: let hosts accept it.
  den.schema.host.includes = [ den.batteries.user-aspects ];
}
