# Verified table rows, negative cases, and recipes for
# docs/src/content/docs/core-concepts/where-config-lands.mdx.
{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        {
          den.default.nixos.system.stateVersion = "25.11";
          den.default.homeManager.home.stateVersion = "25.11";
          den.default.darwin.system.stateVersion = 6;
        }
      ]
      ++ modules;
    }).config;

  fleet =
    {
      ack ? true,
      hmOptIn ? true,
    }:
    {
      den.migrations.user-host-content.acknowledged = ack;
      den.schema.user.classes = lib.mkDefault (if hmOptIn then [ "homeManager" ] else [ "user" ]);
      den.hosts.x86_64-linux.igloo.users = {
        tux = { };
        pingu = { };
      };
      den.hosts.aarch64-darwin.apple.users.tux = { };
    };

  hasEtc = h: k: h.environment.etc ? ${k};
  hasHmVar =
    h: u: k:
    if h ? home-manager then (h.home-manager.users.${u}.home.sessionVariables or { }) ? ${k} else false;
  hasGroup =
    h: u: g:
    builtins.elem g (h.users.users.${u}.extraGroups or [ ]);
  userDesc = h: u: h.users.users.${u}.description or "";
in
{
  flake.tests.docs-where-config-lands = {
    test-host-scope-classes =
      let
        cfg = evaluate [
          (fleet { })
          {
            den.aspects.igloo = {
              nixos.environment.etc.m1.text = "1";
              os.environment.etc.m2.text = "2";
              homeManager.home.sessionVariables.M = "1";
              user.extraGroups = [ "g1" ];
            };
          }
        ];
        ig = cfg.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          nixos = hasEtc ig "m1";
          os = hasEtc ig "m2";
          tuxHm = hasHmVar ig "tux" "M";
          pinguHm = hasHmVar ig "pingu" "M";
          tuxUser = hasGroup ig "tux" "g1";
        };
        expected = {
          nixos = true;
          os = true;
          tuxHm = false;
          pinguHm = false;
          tuxUser = false;
        };
      };

    test-host-includes-and-schema =
      let
        cfg = evaluate [
          (fleet { })
          (
            { den, ... }:
            {
              den.aspects.feat = {
                nixos.environment.etc.from-inc.text = "1";
                homeManager.home.sessionVariables.INC = "1";
              };
              den.aspects.igloo.includes = [ den.aspects.feat ];
              den.schema.host.includes = [
                {
                  nixos.environment.etc.from-schema.text = "1";
                  os.environment.etc.from-schema-os.text = "1";
                  homeManager.home.sessionVariables.SCH = "1";
                }
              ];
            }
          )
        ];
        ig = cfg.flake.nixosConfigurations.igloo.config;
        ap = cfg.flake.darwinConfigurations.apple.config;
      in
      {
        expr = {
          incNixos = hasEtc ig "from-inc";
          incHm = hasHmVar ig "tux" "INC";
          schemaNixos = hasEtc ig "from-schema";
          schemaOsIgloo = hasEtc ig "from-schema-os";
          schemaOsApple = hasEtc ap "from-schema-os";
          schemaHm = hasHmVar ig "tux" "SCH";
        };
        expected = {
          incNixos = true;
          incHm = false;
          schemaNixos = true;
          schemaOsIgloo = true;
          schemaOsApple = true;
          schemaHm = false;
        };
      };

    test-host-include-parametric-user =
      let
        cfg = evaluate [
          (fleet { })
          (
            { den, ... }:
            {
              den.aspects.wireshark =
                { user, ... }:
                {
                  homeManager.home.sessionVariables.WS = "1";
                  user.extraGroups = [ "from-user-class" ];
                  nixos = {
                    programs.wireshark.enable = true;
                    users.users.${user.userName}.extraGroups = [ "wireshark" ];
                  };
                };
              den.aspects.igloo.includes = [ den.aspects.wireshark ];
            }
          )
        ];
        ig = cfg.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          wiresharkEnabled = ig.programs.wireshark.enable;
          tuxHm = hasHmVar ig "tux" "WS";
          tuxUserClass = hasGroup ig "tux" "from-user-class";
          tuxNixos = hasGroup ig "tux" "wireshark";
          pinguNixos = hasGroup ig "pingu" "wireshark";
        };
        expected = {
          wiresharkEnabled = true;
          tuxHm = false;
          tuxUserClass = false;
          tuxNixos = true;
          pinguNixos = true;
        };
      };

    test-darwin-host-classes =
      let
        cfg = evaluate [
          (fleet { })
          {
            den.aspects.apple = {
              nixos.environment.etc.mn.text = "1";
              os.environment.etc.mo.text = "1";
              darwin.environment.etc.md.text = "1";
            };
          }
        ];
        ap = cfg.flake.darwinConfigurations.apple.config;
      in
      {
        expr = {
          nixos = hasEtc ap "mn";
          os = hasEtc ap "mo";
          darwin = hasEtc ap "md";
        };
        expected = {
          nixos = false;
          os = true;
          darwin = true;
        };
      };

    test-user-scope-acknowledged-vs-user-aspects =
      let
        cfgAck = evaluate [
          (fleet { ack = true; })
          {
            den.aspects.tux = {
              homeManager.home.sessionVariables.M = "1";
              user.description = "d-tux";
              nixos.environment.etc.mn.text = "1";
              os.environment.etc.mo.text = "1";
              darwin.environment.etc.md.text = "1";
            };
          }
        ];
        cfgUserAspects = evaluate [
          (fleet { ack = true; })
          (
            { den, ... }:
            {
              den.schema.host.includes = [ den.batteries.user-aspects ];
              den.aspects.tux = {
                nixos.environment.etc.mn.text = "1";
                os.environment.etc.mo.text = "1";
                darwin.environment.etc.md.text = "1";
              };
            }
          )
        ];
        igAck = cfgAck.flake.nixosConfigurations.igloo.config;
        apAck = cfgAck.flake.darwinConfigurations.apple.config;
        igUA = cfgUserAspects.flake.nixosConfigurations.igloo.config;
        apUA = cfgUserAspects.flake.darwinConfigurations.apple.config;
      in
      {
        expr = {
          tuxHm = hasHmVar igAck "tux" "M";
          pinguHm = hasHmVar igAck "pingu" "M";
          tuxUserIgloo = userDesc igAck "tux";
          tuxUserApple = userDesc apAck "tux";
          ackIglooNixos = hasEtc igAck "mn";
          ackIglooOs = hasEtc igAck "mo";
          ackAppleDarwin = hasEtc apAck "md";
          uaIglooNixos = hasEtc igUA "mn";
          uaIglooOs = hasEtc igUA "mo";
          uaIglooDarwin = hasEtc igUA "md";
          uaAppleDarwin = hasEtc apUA "md";
        };
        expected = {
          tuxHm = true;
          pinguHm = false;
          tuxUserIgloo = "d-tux";
          tuxUserApple = "d-tux";
          ackIglooNixos = false;
          ackIglooOs = false;
          ackAppleDarwin = false;
          uaIglooNixos = true;
          uaIglooOs = true;
          uaIglooDarwin = false;
          uaAppleDarwin = true;
        };
      };

    # Negative control against Den's real default user.classes = [ "user" ].
    test-default-user-classes-no-hm =
      let
        cfg = evaluate [
          {
            den.migrations.user-host-content.acknowledged = true;
            den.hosts.x86_64-linux.igloo.users.tux = { };
            den.aspects.tux = {
              homeManager.home.sessionVariables.M = "1";
              user.description = "d-nohm";
            };
          }
        ];
        ig = cfg.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          hasHm = ig ? home-manager;
          tuxUser = userDesc ig "tux";
        };
        expected = {
          hasHm = false;
          tuxUser = "d-nohm";
        };
      };

    test-user-schema-includes =
      let
        cfg = evaluate [
          (fleet { ack = true; })
          {
            den.schema.user.includes = [
              {
                homeManager.home.sessionVariables.ALL = "1";
                user.description = "d-all";
                nixos.environment.etc.mn.text = "1";
              }
            ];
          }
        ];
        ig = cfg.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          tuxHm = hasHmVar ig "tux" "ALL";
          pinguHm = hasHmVar ig "pingu" "ALL";
          tuxUser = userDesc ig "tux";
          pinguUser = userDesc ig "pingu";
          iglooNixos = hasEtc ig "mn";
        };
        expected = {
          tuxHm = true;
          pinguHm = true;
          tuxUser = "d-all";
          pinguUser = "d-all";
          iglooNixos = false;
        };
      };

    test-den-default-static-and-host-arg =
      let
        cfg = evaluate [
          (fleet { ack = false; })
          {
            den.default = {
              homeManager.home.sessionVariables.DEF = "1";
              user.description = "d-def";
              nixos =
                { host, pkgs, ... }:
                {
                  boot.kernelPackages = pkgs.linuxPackages;
                  environment.etc.from-def.text = host.name;
                };
            };
          }
        ];
        ig = cfg.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          tuxHm = hasHmVar ig "tux" "DEF";
          pinguHm = hasHmVar ig "pingu" "DEF";
          tuxUser = userDesc ig "tux";
          pinguUser = userDesc ig "pingu";
          fromDef = ig.environment.etc.from-def.text;
          kernelOk = ig.boot.kernelPackages.kernel ? drvPath;
        };
        expected = {
          tuxHm = true;
          pinguHm = true;
          tuxUser = "d-def";
          pinguUser = "d-def";
          fromDef = "igloo";
          kernelOk = true;
        };
      };

    test-den-default-parametric-host-throws-under-transition =
      let
        cfg = evaluate [
          (fleet { ack = false; })
          {
            den.default.includes = [
              (
                { host, ... }:
                {
                  nixos =
                    { pkgs, ... }:
                    {
                      boot.kernelPackages = pkgs.linuxPackages;
                    };
                }
              )
            ];
          }
        ];
      in
      {
        expectedError = {
          type = "ThrownError";
          msg = "defined multiple times";
        };
        expr = cfg.flake.nixosConfigurations.igloo.config.boot.kernelPackages.kernel.drvPath;
      };

    test-den-default-parametric-host-acknowledged =
      let
        cfg = evaluate [
          (fleet { ack = true; })
          {
            den.default.includes = [
              (
                { host, ... }:
                {
                  nixos =
                    { pkgs, ... }:
                    {
                      boot.kernelPackages = pkgs.linuxPackages;
                      environment.etc.from-param.text = host.name;
                    };
                }
              )
            ];
          }
        ];
        ig = cfg.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          text = ig.environment.etc.from-param.text;
          kernelOk = ig.boot.kernelPackages.kernel ? drvPath;
        };
        expected = {
          text = "igloo";
          kernelOk = true;
        };
      };

    test-provides-to-users-host-and-feature =
      let
        cfgHost = evaluate [
          (fleet { ack = true; })
          {
            den.aspects.igloo.provides.to-users = {
              homeManager.programs.bash.enable = true;
              user.extraGroups = [ "g-tu" ];
              nixos.environment.etc.from-tu.text = "1";
            };
          }
        ];
        cfgParam = evaluate [
          (fleet { ack = true; })
          {
            den.aspects.igloo.provides.to-users =
              { user, ... }:
              {
                homeManager.programs.helix.enable = user.name == "tux";
                nixos.environment.etc."tu-${user.name}".text = user.name;
              };
          }
        ];
        cfgFeat = evaluate [
          (fleet { ack = true; })
          (
            { den, ... }:
            {
              den.aspects.hyprland = {
                nixos.programs.hyprland.enable = true;
                provides.to-users.homeManager.wayland.windowManager.hyprland.enable = true;
              };
              den.aspects.wireshark = {
                nixos.programs.wireshark.enable = true;
                provides.to-users.user.extraGroups = [ "wireshark" ];
              };
              den.aspects.igloo.includes = [
                den.aspects.hyprland
                den.aspects.wireshark
              ];
            }
          )
        ];
        igHost = cfgHost.flake.nixosConfigurations.igloo.config;
        igParam = cfgParam.flake.nixosConfigurations.igloo.config;
        igFeat = cfgFeat.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          tuxBash = igHost.home-manager.users.tux.programs.bash.enable;
          pinguBash = igHost.home-manager.users.pingu.programs.bash.enable;
          tuxGroup = hasGroup igHost "tux" "g-tu";
          pinguGroup = hasGroup igHost "pingu" "g-tu";
          hostNixos = hasEtc igHost "from-tu";
          tuxHelix = igParam.home-manager.users.tux.programs.helix.enable;
          pinguHelix = igParam.home-manager.users.pingu.programs.helix.enable;
          paramNixosTux = hasEtc igParam "tu-tux";
          paramNixosPingu = hasEtc igParam "tu-pingu";
          featHyprNixos = igFeat.programs.hyprland.enable;
          featHyprTux = igFeat.home-manager.users.tux.wayland.windowManager.hyprland.enable;
          featHyprPingu = igFeat.home-manager.users.pingu.wayland.windowManager.hyprland.enable;
          featWsNixos = igFeat.programs.wireshark.enable;
          featWsTux = hasGroup igFeat "tux" "wireshark";
          featWsPingu = hasGroup igFeat "pingu" "wireshark";
        };
        expected = {
          tuxBash = true;
          pinguBash = true;
          tuxGroup = true;
          pinguGroup = true;
          hostNixos = true;
          tuxHelix = true;
          pinguHelix = false;
          paramNixosTux = true;
          paramNixosPingu = true;
          featHyprNixos = true;
          featHyprTux = true;
          featHyprPingu = true;
          featWsNixos = true;
          featWsTux = true;
          featWsPingu = true;
        };
      };

    test-provides-tux-vs-child-tux-vs-tux-at-igloo-vs-stuff =
      let
        twoHosts = {
          den.migrations.user-host-content.acknowledged = true;
          den.schema.user.classes = lib.mkDefault [ "homeManager" ];
          den.hosts.x86_64-linux.igloo.users = {
            tux = { };
            pingu = { };
          };
          den.hosts.x86_64-linux.iceberg.users.tux = { };
        };
        cfgProv = evaluate [
          twoHosts
          {
            den.aspects.igloo.provides.tux = {
              homeManager.programs.tmux.enable = true;
              user.extraGroups = [ "g-pt" ];
              nixos.environment.etc.pt-nixos.text = "1";
            };
          }
        ];
        cfgChild = evaluate [
          twoHosts
          {
            den.aspects.igloo = {
              tux = {
                homeManager.programs.tmux.enable = true;
                user.extraGroups = [ "g-ct" ];
                nixos.environment.etc.ct-nixos.text = "1";
              };
              stuff = {
                homeManager.home.sessionVariables.ST = "1";
                nixos.environment.etc.st-nixos.text = "1";
              };
            };
          }
        ];
        cfgAt = evaluate [
          twoHosts
          {
            den.aspects."tux@igloo" = {
              homeManager.programs.tmux.enable = true;
              user.extraGroups = [ "g-at" ];
              nixos.environment.etc.at-nixos.text = "1";
            };
          }
        ];
        igP = cfgProv.flake.nixosConfigurations.igloo.config;
        icP = cfgProv.flake.nixosConfigurations.iceberg.config;
        igC = cfgChild.flake.nixosConfigurations.igloo.config;
        icC = cfgChild.flake.nixosConfigurations.iceberg.config;
        igA = cfgAt.flake.nixosConfigurations.igloo.config;
        icA = cfgAt.flake.nixosConfigurations.iceberg.config;
      in
      {
        expr = {
          provTuxHm = igP.home-manager.users.tux.programs.tmux.enable;
          provPinguHm = igP.home-manager.users.pingu.programs.tmux.enable;
          provIcebergTuxHm = icP.home-manager.users.tux.programs.tmux.enable;
          provTuxUser = hasGroup igP "tux" "g-pt";
          provIglooNixos = hasEtc igP "pt-nixos";

          childTuxHm = igC.home-manager.users.tux.programs.tmux.enable;
          childPinguHm = igC.home-manager.users.pingu.programs.tmux.enable;
          childIcebergTuxHm = icC.home-manager.users.tux.programs.tmux.enable;
          childTuxUser = hasGroup igC "tux" "g-ct";
          childIglooNixos = hasEtc igC "ct-nixos";
          stuffHm = hasHmVar igC "tux" "ST";
          stuffNixos = hasEtc igC "st-nixos";

          atTuxHm = igA.home-manager.users.tux.programs.tmux.enable;
          atPinguHm = igA.home-manager.users.pingu.programs.tmux.enable;
          atIcebergTuxHm = icA.home-manager.users.tux.programs.tmux.enable;
          atTuxUser = hasGroup igA "tux" "g-at";
          atIglooNixos = hasEtc igA "at-nixos";
        };
        expected = {
          provTuxHm = true;
          provPinguHm = false;
          provIcebergTuxHm = false;
          provTuxUser = true;
          provIglooNixos = true;

          childTuxHm = true;
          childPinguHm = false;
          childIcebergTuxHm = false;
          childTuxUser = true;
          childIglooNixos = false;
          stuffHm = false;
          stuffNixos = false;

          atTuxHm = true;
          atPinguHm = false;
          atIcebergTuxHm = false;
          atTuxUser = true;
          atIglooNixos = false;
        };
      };

    test-host-aspects-one-user-vs-all =
      let
        cfgOne = evaluate [
          (fleet { ack = true; })
          (
            { den, ... }:
            {
              den.aspects.my-feature.homeManager.home.sessionVariables.MF = "1";
              den.aspects.igloo.includes = [ den.aspects.my-feature ];
              den.aspects.tux.includes = [ den.batteries.host-aspects ];
            }
          )
        ];
        cfgAll = evaluate [
          (fleet { ack = true; })
          (
            { den, ... }:
            {
              den.aspects.my-feature.homeManager.home.sessionVariables.MF = "1";
              den.aspects.igloo.includes = [ den.aspects.my-feature ];
              den.schema.user.includes = [ den.batteries.host-aspects ];
            }
          )
        ];
        igOne = cfgOne.flake.nixosConfigurations.igloo.config;
        igAll = cfgAll.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          oneTux = hasHmVar igOne "tux" "MF";
          onePingu = hasHmVar igOne "pingu" "MF";
          allTux = hasHmVar igAll "tux" "MF";
          allPingu = hasHmVar igAll "pingu" "MF";
        };
        expected = {
          oneTux = true;
          onePingu = false;
          allTux = true;
          allPingu = true;
        };
      };

    test-user-provides-to-host-with-and-without-mutual-provider =
      let
        twoHosts = {
          den.migrations.user-host-content.acknowledged = true;
          den.schema.user.classes = lib.mkDefault [ "homeManager" ];
          den.hosts.x86_64-linux.igloo.users = {
            tux = { };
            pingu = { };
          };
          den.hosts.x86_64-linux.iceberg.users.tux = { };
        };
        userConfig = {
          den.aspects.tux = {
            user.extraGroups = [ "wheel" ];
            provides.igloo = {
              homeManager.programs.tmux.enable = true;
              nixos.programs.neovim.enable = true;
            };
            provides.to-hosts =
              { host, ... }:
              {
                homeManager.home.sessionVariables.TH = "1";
                nixos.environment.etc."user-host-note".text = host.name;
              };
          };
        };
        cfgWithout = evaluate [
          twoHosts
          userConfig
        ];
        cfgWith = evaluate [
          twoHosts
          userConfig
          (
            { den, ... }:
            {
              den.schema.host.includes = [ den.batteries.mutual-provider ];
            }
          )
        ];
        igNo = cfgWithout.flake.nixosConfigurations.igloo.config;
        icNo = cfgWithout.flake.nixosConfigurations.iceberg.config;
        igYes = cfgWith.flake.nixosConfigurations.igloo.config;
        icYes = cfgWith.flake.nixosConfigurations.iceberg.config;
      in
      {
        expr = {
          # Home Manager and user class work without mutual-provider.
          noMutualTuxIglooTmux = igNo.home-manager.users.tux.programs.tmux.enable;
          noMutualPinguIglooTmux = igNo.home-manager.users.pingu.programs.tmux.enable;
          noMutualTuxIcebergTmux = icNo.home-manager.users.tux.programs.tmux.enable;
          noMutualToHostsHmIgloo = hasHmVar igNo "tux" "TH";
          noMutualToHostsHmIceberg = hasHmVar icNo "tux" "TH";
          noMutualWheel = hasGroup igNo "tux" "wheel";
          # Host-class nixos stays out without mutual-provider.
          noMutualNeovim = igNo.programs.neovim.enable;
          noMutualNote = hasEtc igNo "user-host-note";
          # With mutual-provider, host-class nixos lands on matching hosts.
          withMutualNeovim = igYes.programs.neovim.enable;
          withMutualIcebergNeovim = icYes.programs.neovim.enable;
          withMutualIglooNote = igYes.environment.etc."user-host-note".text;
          withMutualIcebergNote = icYes.environment.etc."user-host-note".text;
        };
        expected = {
          noMutualTuxIglooTmux = true;
          noMutualPinguIglooTmux = false;
          noMutualTuxIcebergTmux = false;
          noMutualToHostsHmIgloo = true;
          noMutualToHostsHmIceberg = true;
          noMutualWheel = true;
          noMutualNeovim = false;
          noMutualNote = false;
          withMutualNeovim = true;
          withMutualIcebergNeovim = false;
          withMutualIglooNote = "igloo";
          withMutualIcebergNote = "iceberg";
        };
      };

    test-standalone-home =
      let
        cfg = evaluate [
          (fleet { ack = true; })
          (
            { den, ... }:
            {
              den.homes.x86_64-linux.solo = { };
              den.homes.x86_64-linux."solo@igloo" = { };
              den.aspects.solo = {
                includes = [ den.batteries.define-user ];
                homeManager.home.sessionVariables.SOLO = "1";
                nixos.environment.etc.from-solo.text = "1";
                user.description = "ignored";
              };
              den.aspects."solo@igloo" = {
                homeManager.home.sessionVariables.BOUND = "1";
                nixos.environment.etc.from-bound-home.text = "1";
                user.description = "also-ignored";
              };
            }
          )
        ];
        solo = cfg.flake.homeConfigurations.solo.config;
        bound = cfg.flake.homeConfigurations."solo@igloo".config;
        ig = cfg.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          soloVar = solo.home.sessionVariables.SOLO or null;
          soloUser = solo.home.username;
          boundSoloVar = bound.home.sessionVariables.SOLO or null;
          boundVar = bound.home.sessionVariables.BOUND or null;
          boundUser = bound.home.username;
          iglooGotSoloNixos = hasEtc ig "from-solo";
          iglooGotBoundNixos = hasEtc ig "from-bound-home";
          iglooGotSoloUser = ig.users.users ? solo;
        };
        expected = {
          soloVar = "1";
          soloUser = "solo";
          boundSoloVar = "1";
          boundVar = "1";
          boundUser = "solo";
          iglooGotSoloNixos = false;
          iglooGotBoundNixos = false;
          iglooGotSoloUser = false;
        };
      };
  };
}
