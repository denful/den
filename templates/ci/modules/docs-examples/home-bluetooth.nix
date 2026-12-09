{ inputs, lib, ... }:
let
  example =
    { den, lib, ... }:
    let
      desktops = [
        "laptop"
        "desktop"
      ];
    in
    {
      den.aspects =
        lib.genAttrs desktops (_: {
          includes = [ den.aspects.bluetooth ];
        })
        // {
          bluetooth = {
            nixos =
              { ... }:
              {
                hardware.bluetooth.enable = true;
              };
            applet.homeManager =
              { ... }:
              {
                services.blueman-applet.enable = true;
              };
          };
        };

      den.policies.alice-blueman =
        { host, user, ... }:
        lib.optional (
          lib.elem host.name desktops && user.name == "alice" && lib.elem "homeManager" user.classes
        ) (den.lib.policy.include den.aspects.bluetooth.applet);
      den.schema.user.includes = [ den.policies.alice-blueman ];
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
            den.schema.user.classes = [
              "user"
              "homeManager"
            ];
            den.hosts.x86_64-linux = {
              laptop.users = {
                alice = { };
                bob = { };
              };
              desktop.users.alice = { };
              server.users.alice = { };
            };
          }
        )
      ];
    }).config;

  host = name: config.flake.nixosConfigurations.${name}.config;
  applet = name: user: (host name).home-manager.users.${user}.services.blueman-applet.enable;
in
{
  flake.tests.docs-home-bluetooth.test-selected-hosts-and-user = {
    expr = {
      bluetooth = map (name: (host name).hardware.bluetooth.enable) [
        "laptop"
        "desktop"
        "server"
      ];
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
      applet = [
        true
        true
        false
        false
      ];
    };
  };
}
