{ denTest, lib, ... }:
{
  flake.tests.alias-module-key-boundary.test-deferred-key = denTest (
    { den, igloo, ... }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.aspects.source.nixos.boot.kernelParams = [ "alias-boundary-carried" ];
      den.aspects.xx.yy.nixos = den.aspects.source.nixos;
      den.aspects.other.nixos = { pkgs, ... }: {
        imports = [
          {
            key = ''nixos@<?>/["source"]'';
            boot.kernelParams = [ "alias-boundary-other" ];
          }
        ];
      };
      den.aspects.igloo.includes = [
        den.aspects.other
        den.aspects.xx.yy
      ];
      expr = lib.sort lib.lessThan (
        builtins.filter (lib.hasPrefix "alias-boundary-") igloo.boot.kernelParams
      );
      expected = [
        "alias-boundary-carried"
        "alias-boundary-other"
      ];
    }
  );
}
