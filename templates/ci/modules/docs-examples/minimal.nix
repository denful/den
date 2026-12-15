{ inputs, lib, ... }:
let
  flake = (import ../../../minimal/flake.nix).outputs {
    inherit (inputs) den nixpkgs import-tree;
  };
  inherit (flake.nixosConfigurations.igloo) config;
  inherit (flake.packages.x86_64-linux) igloo;
in
{
  flake.tests.docs-minimal.test-template-quickstart = {
    expr = {
      systemBuild = lib.hasSuffix ".drv" config.system.build.toplevel.drvPath;
      hello = builtins.any (pkg: lib.getName pkg == "hello") config.environment.systemPackages;
      wrapper = lib.hasSuffix "-igloo.drv" igloo.drvPath;
      groups = builtins.sort builtins.lessThan config.users.users.tux.extraGroups;
    };
    expected = {
      systemBuild = true;
      hello = true;
      wrapper = true;
      groups = [
        "audio"
        "networkmanager"
        "wheel"
      ];
    };
  };
}
