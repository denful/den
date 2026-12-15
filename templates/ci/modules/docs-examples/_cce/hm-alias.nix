{ den, lib, ... }:
let
  hmAlias =
    { class, aspect-chain }:
    den.batteries.forward {
      each = lib.singleton class;
      fromClass = _: "hm";
      intoClass = _: "homeManager";
      intoPath = _: [ ];
      fromAspect = _: lib.head aspect-chain;
      adaptArgs =
        { config, ... }:
        {
          osConfig = config;
        };
    };
in
{
  den.aspects.tux = {
    includes = [ hmAlias ];
    hm =
      { osConfig, ... }:
      {
        programs.fish.enable = true;
        home.keyboard.model = osConfig.networking.hostName;
      };
  };
}
