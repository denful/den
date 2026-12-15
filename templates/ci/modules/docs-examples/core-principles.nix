{ inputs, ... }:
let
  evaluate =
    modules:
    (inputs.nixpkgs.lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  os = cfg: name: cfg.flake.nixosConfigurations.${name}.config;
  feature =
    { den, ... }:
    {
      den.default.includes = [ den.batteries.define-user ];
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";

      den.hosts.x86_64-linux.igloo.users.tux.classes = [
        "user"
        "homeManager"
      ];
      den.hosts.x86_64-linux.iceberg.users.tux.classes = [
        "user"
        "homeManager"
      ];

      den.aspects.editing = {
        nixos.programs.vim.enable = true;
        provides.to-users.homeManager.programs.vim.enable = true;
      };
      den.aspects.igloo.includes = [ den.aspects.editing ];
    };

  contextConfig = evaluate [
    (
      { den, ... }:
      {
        den.default.nixos.system.stateVersion = "25.11";
        den.hosts.x86_64-linux.igloo.users = {
          tux = { };
          pingu = { };
        };
        den.hosts.x86_64-linux.iceberg = { };
        den.aspects.per-user =
          { host, user, ... }:
          {
            nixos.environment.etc."scope-${user.name}".text = host.name;
          };
        den.aspects.wrapper.includes = [ den.aspects.per-user ];
        den.aspects.igloo.includes = [ den.aspects.wrapper ];
        den.aspects.iceberg.includes = [ den.aspects.wrapper ];
      }
    )
  ];
  portConfig =
    emit:
    evaluate [
      {
        den.default.nixos.system.stateVersion = "25.11";
        den.hosts.x86_64-linux.igloo = { };
        den.attributes.openPorts.description = "Ports requested by configuration";
        den.aspects.igloo.nixos =
          { openPorts, ... }:
          {
            networking.firewall.allowedTCPPorts = openPorts;
          };
      }
      (inputs.nixpkgs.lib.optionalAttrs emit { den.aspects.igloo.openPorts = [ 443 ]; })
    ];
in
{
  flake.tests.docs-core-principles = {
    test-feature-selection-and-delivery = {
      expr =
        let
          cfg = evaluate [ feature ];
        in
        map
          (
            name:
            let
              host = os cfg name;
              home = host.home-manager.users.tux;
            in
            {
              systemVim = host.programs.vim.enable;
              homeVim = home.programs.vim.enable;
              inherit (home.home) username homeDirectory stateVersion;
            }
          )
          [
            "igloo"
            "iceberg"
          ];
      expected = [
        {
          systemVim = true;
          homeVim = true;
          username = "tux";
          homeDirectory = "/home/tux";
          stateVersion = "25.11";
        }
        {
          systemVim = false;
          homeVim = false;
          username = "tux";
          homeDirectory = "/home/tux";
          stateVersion = "25.11";
        }
      ];
    };

    test-context-binding-on-host-includes = {
      expr =
        let
          files = name: (os contextConfig name).environment.etc;
        in
        {
          tux = (files "igloo").scope-tux.text;
          pingu = (files "igloo").scope-pingu.text;
          noUser = (files "iceberg") ? scope-tux;
        };
      expected = {
        tux = "igloo";
        pingu = "igloo";
        noUser = false;
      };
    };

    test-quirk-is-data-for-a-module = {
      expr = map (emit: (os (portConfig emit) "igloo").networking.firewall.allowedTCPPorts) [
        false
        true
      ];
      expected = [
        [ ]
        [ 443 ]
      ];
    };
  };
}
