{ den, lib, ... }:
let
  # Custom `persys` forwards config into nixos.environment.persistence."<dir>"
  # only if the impermanence module is imported on the host.
  # `impermanence.persistence-dir` is a user-defined option naming <dir>.
  persys =
    { class, aspect-chain }:
    den.batteries.forward {
      each = lib.singleton true;
      fromClass = _item: "persys";
      intoClass = _item: class;
      intoPath =
        _item:
        { config, ... }: # access intoClass module arguments:
        [
          "environment"
          "persistence"
          config.impermanence.persistence-dir
        ];
      fromAspect = _item: lib.head aspect-chain;
      guard = { options, ... }: options ? environment.persistence;
    };
in
{
  den.aspects.my-laptop.includes = [ persys ];

  # becomes nixos.environment.persistence."<dir>".hideMounts = true;
  den.aspects.my-laptop.persys.hideMounts = true;

  den.aspects.igloo.includes = [ den.aspects.my-laptop ];
}
