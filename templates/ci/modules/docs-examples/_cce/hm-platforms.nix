{ den, lib, ... }:
let
  hmPlatforms =
    { class, aspect-chain }:
    den.batteries.forward {
      each = [
        "Linux"
        "Darwin"
        "Aarch64"
        "64bit"
      ];
      fromClass = platform: "hm${platform}";
      intoClass = _: "homeManager";
      intoPath = _: [ ];
      fromAspect = _: lib.head aspect-chain;
      guard = { pkgs, ... }: platform: lib.mkIf pkgs.stdenv."is${platform}";
      adaptArgs =
        { config, ... }:
        {
          osConfig = config;
        };
    };
in
{
  den.aspects.tux = {
    includes = [ hmPlatforms ];

    hmLinux =
      { pkgs, ... }:
      {
        home.packages = [ pkgs.wl-clipboard-rs ];
      };

    hmDarwin =
      { pkgs, ... }:
      {
        home.packages = [ pkgs.iterm2 ];
      };
  };
}
