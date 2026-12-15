# The homepage quick start: docs/src/components/home/Home.astro
{ inputs, lib, ... }:
let
  # modules/bluetooth.nix, as the homepage shows it.
  example =
    { den, ... }:
    {
      den.aspects.bluetooth = {
        nixos.hardware.bluetooth.enable = true;
        user =
          { pkgs, ... }:
          {
            packages = [ pkgs.blueman ];
          };
      };

      den.aspects.igloo.includes = [ den.aspects.bluetooth ];
      den.aspects.tux.includes = [ den.aspects.bluetooth ];
    };

  # The minimal template's own modules, which `nix flake init` copies. tux has
  # no Home Manager.
  template = [
    ../../../minimal/modules/den.nix
    ../../../minimal/modules/nh.nix
  ];

  igloo =
    extra:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = template ++ [ example ] ++ extra;
    }).config.flake.nixosConfigurations.igloo.config;

  observe = cfg: {
    bluetooth = cfg.hardware.bluetooth.enable;
    tuxPackages = map (p: p.pname) cfg.users.users.tux.packages;
    # The page shows the --json output: one store path per package, ending in
    # the package name and version.
    tuxPackagePaths = map (p: lib.hasPrefix "blueman-" p.name) cfg.users.users.tux.packages;
    warnings = cfg.warnings;
  };

  expected = {
    bluetooth = true;
    tuxPackages = [ "blueman" ];
    tuxPackagePaths = [ true ];
    warnings = [ ];
  };
in
{
  flake.tests.docs-home-quickstart = {
    test-machine-and-user = {
      expr = observe (igloo [ ]);
      inherit expected;
    };

    # The same result once user-scope OS content no longer reaches the host.
    test-machine-and-user-after-transition = {
      expr = observe (igloo [ { den.migrations.user-host-content.acknowledged = true; } ]);
      inherit expected;
    };
  };
}
