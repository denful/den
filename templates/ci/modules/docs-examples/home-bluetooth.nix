{ inputs, lib, ... }:
let
  example =
    { den, lib, ... }:
    {
      den.aspects.bluetooth = {
        nixos.hardware.bluetooth.enable = true;
        applet.homeManager.services.blueman-applet.enable = true;
        includes = [ den.policies.bluetooth-applet ];
      };

      den.aspects.laptop.includes = [ den.aspects.bluetooth ];
      den.aspects.desktop.includes = [ den.aspects.bluetooth ];

      den.policies.bluetooth-applet =
        { user, ... }:
        lib.optional (lib.elem "homeManager" user.classes) (
          den.lib.policy.include den.aspects.bluetooth.applet
        );
    };

  config =
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        example
        (
          { den, ... }:
          {
            den.default.includes = [ den.batteries.define-user ];
            den.default.nixos.system.stateVersion = "25.11";
            den.default.homeManager.home.stateVersion = "25.11";
            den.hosts.x86_64-linux = {
              laptop.users = {
                alice.classes = [
                  "user"
                  "homeManager"
                ];
                bob.classes = [
                  "user"
                  "homeManager"
                ];
                casey = { };
              };
              desktop.users.alice.classes = [
                "user"
                "homeManager"
              ];
              server.users.alice.classes = [
                "user"
                "homeManager"
              ];
            };
          }
        )
      ];
    }).config;

  host = name: config.flake.nixosConfigurations.${name}.config;
  applet = name: user: (host name).home-manager.users.${user}.services.blueman-applet.enable;
in
{
  flake.tests.docs-home-bluetooth.test-selected-hosts-and-home-manager-users = {
    expr = {
      bluetooth = map (name: (host name).hardware.bluetooth.enable) [
        "laptop"
        "desktop"
        "server"
      ];
      noHomeManager = {
        account = (host "laptop").users.users ? casey;
        home = (host "laptop").home-manager.users ? casey;
      };
      applet = [
        (applet "laptop" "alice")
        (applet "desktop" "alice")
        (applet "laptop" "bob")
        (applet "server" "alice")
      ];
    };
    expected = {
      bluetooth = [
        true
        true
        false
      ];
      noHomeManager = {
        account = true;
        home = false;
      };
      applet = [
        true
        true
        true
        false
      ];
    };
  };
}
