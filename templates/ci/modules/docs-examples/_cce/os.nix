{ den, lib, ... }:
let
  # The same behaviour as den's built-in os class, written with forward.
  # It is for illustration: the built-in already does this.
  os-class =
    { class, aspect-chain }:
    den.batteries.forward {
      each = [
        "nixos"
        "darwin"
      ];
      fromClass = _: "os";
      intoClass = lib.id;
      intoPath = _: [ ]; # top-level
      fromAspect = _: lib.head aspect-chain;
    };
in
{
  den.aspects.my-laptop = {
    os.environment.etc.os-marker.text = "both"; # on both NixOS and macOS
  };
  den.aspects.igloo.includes = [ den.aspects.my-laptop ];
}
