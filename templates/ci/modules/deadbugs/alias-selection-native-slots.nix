{ denTest, lib, ... }:
let
  cell =
    { reverse, perUser }:
    denTest (
      { den, igloo, ... }:
      let
        authored = if perUser then "k[0]" else "k[<+>0]";
        wanted = [
          "review-authored"
          "review-extension"
        ]
        ++ (
          if perUser then
            [
              "review-source-pingu"
              "review-source-tux"
            ]
          else
            [ "review-source" ]
        );
      in
      {
        den.hosts.x86_64-linux.igloo.users = {
          tux = { };
          pingu = { };
        };
        den.aspects.a1.c.k.nixos =
          if perUser then
            ({ user, ... }: { boot.kernelParams = [ "review-source-${user.name}" ]; })
          else
            { boot.kernelParams = [ "review-source" ]; };
        den.aspects.xx.yy = lib.mkMerge [
          den.aspects.a1.c
          {
            k.nixos.boot.kernelParams = [ "review-extension" ];
            ${authored}.nixos.boot.kernelParams = [ "review-authored" ];
          }
        ];
        den.aspects.igloo.includes =
          if reverse then
            [
              den.aspects.xx.yy.${authored}
              den.aspects.xx.yy.k
            ]
          else
            [
              den.aspects.xx.yy.k
              den.aspects.xx.yy.${authored}
            ];
        expr = lib.sort lib.lessThan (builtins.filter (lib.hasPrefix "review-") igloo.boot.kernelParams);
        expected = wanted;
      }
    );
in
{
  flake.tests.review-825-split-collision = {
    test-native-slot-alias-first = cell {
      reverse = false;
      perUser = true;
    };
    test-native-slot-authored-first = cell {
      reverse = true;
      perUser = true;
    };
    test-marker-alias-first = cell {
      reverse = false;
      perUser = false;
    };
    test-marker-authored-first = cell {
      reverse = true;
      perUser = false;
    };
  };
}
