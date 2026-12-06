{
  denTest,
  inputs,
  lib,
  ...
}:
{
  flake.tests.alias-selection-lazy-input.test-targeted-unused-payload = denTest (
    { den, igloo, ... }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.quirks.aliasPoison.description = "Unused targeted argument";
      den.aspects.source.nixos =
        { aliasPoison, ... }:
        {
          boot.kernelParams = [ "alias-lazy" ];
        };
      den.aspects.xx.yy.nixos = den.aspects.source.nixos;
      den.aspects.igloo.includes = [
        den.aspects.source
        den.aspects.xx.yy
      ];
      den.policies.alias-lazy =
        { host, ... }:
        let
          inherit (den.lib.policy) pipe;
        in
        [
          (pipe.from "aliasPoison" [
            (pipe.append (abort "alias selection forced an unused pipe item"))
            (pipe.to [ den.aspects.source ])
          ])
        ];
      den.default.includes = [ den.policies.alias-lazy ];
      expr = builtins.filter (x: x == "alias-lazy") igloo.boot.kernelParams;
      expected = [
        "alias-lazy"
        "alias-lazy"
      ];
    }
  );
  flake.tests.alias-selection-lazy-input.test-selector-does-not-read-module = {
    expr =
      let
        inherit (import "${inputs.den.outPath}/nix/lib/aspects/fx/alias-selection.nix" { inherit lib; })
          release
          ;
        original = {
          scope = "host";
          path = [ "source" ];
          class = "nixos";
          location = "source";
        };
        selected = release [
          {
            __denAlias = original // {
              carried = null;
            };
            imports = [ (abort "selection forced original module payload") ];
          }
          {
            __denAlias = original // {
              path = [ "alias" ];
              location = "alias";
              carried = original // {
                meetsNative = true;
              };
            };
            imports = abort "selection forced carried module payload";
          }
        ];
      in
      builtins.length selected == 1 && !(builtins.head selected ? __denAlias);
    expected = true;
  };
}
