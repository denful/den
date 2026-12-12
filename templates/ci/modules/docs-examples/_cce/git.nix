{ den, lib, ... }:
let
  gitClass =
    { class, aspect-chain }:
    den.batteries.forward {
      each = lib.singleton true;
      fromClass = _: "git";
      intoClass = _: "homeManager";
      intoPath = _: [
        "programs"
        "git"
      ];
      fromAspect = _: lib.head aspect-chain;
      guard = { config, ... }: _: lib.mkIf config.programs.git.enable;
    };
in
{
  den.aspects.tux = {
    includes = [ gitClass ];
    git.settings.user.email = "root@linux.com";
    homeManager.programs.git.enable = true;
  };
}
