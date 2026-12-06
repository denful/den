{ denTest, lib, ... }:
{
  flake.tests.alias-selection-forward-boundary.test-map-keeps-only-carrier = denTest (
    { den, igloo, ... }:
    let
      forward =
        { class, aspect-chain }:
        den.provides.forward {
          each = [ class ];
          fromClass = _: "aliasProbe";
          intoClass = _: "nixos";
          intoPath = _: [ ];
          fromAspect = _: lib.head aspect-chain;
          guard = { ... }: true;
          mapModule = _: m: {
            imports = builtins.filter (
              x: builtins.isAttrs x && lib.hasPrefix "aliasProbe@xx/yy" (x.key or "")
            ) m.imports;
          };
        };
    in
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.aspects.source.aliasProbe.boot.kernelParams = [ "alias-map-kept" ];
      den.aspects.xx.yy.aliasProbe = den.aspects.source.aliasProbe;
      den.aspects.igloo.includes = [
        den.aspects.source
        den.aspects.xx.yy
        forward
      ];
      expr = builtins.elem "alias-map-kept" igloo.boot.kernelParams;
      expected = true;
    }
  );
}
