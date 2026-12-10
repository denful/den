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

  # The minimal template's igloo and tux. tux has no Home Manager.
  template =
    { den, ... }:
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo.users.tux.classes = [ "user" ];
      den.aspects.igloo.nixos = {
        boot.loader.grub.enable = false;
        fileSystems."/".device = "/dev/null";
        fileSystems."/".fsType = "auto";
      };
      den.aspects.tux.includes = [ den.batteries.primary-user ];
    };

  igloo =
    extra:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        template
        example
      ]
      ++ extra;
    }).config.flake.nixosConfigurations.igloo.config;

  observe = cfg: {
    bluetooth = cfg.hardware.bluetooth.enable;
    tuxPackages = map (p: p.pname) cfg.users.users.tux.packages;
    warnings = cfg.warnings;
  };

  expected = {
    bluetooth = true;
    tuxPackages = [ "blueman" ];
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
