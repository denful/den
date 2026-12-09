# Examples from docs/src/content/docs/examples/default-template.mdx (templates/default).
{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;

  # Exact module definitions from templates/default/modules/{hosts,igloo,tux,defaults,vm}.nix.
  templateHosts = {
    den.hosts.x86_64-linux.igloo.users.tux = { };
  };

  templateIgloo = {
    den.aspects.igloo = {
      nixos =
        { pkgs, ... }:
        {
          environment.systemPackages = [ pkgs.hello ];
        };
      provides.to-users.homeManager =
        { pkgs, ... }:
        {
          home.packages = [ pkgs.vim ];
        };
    };
  };

  templateTux =
    { den, ... }:
    {
      den.aspects.tux = {
        includes = [
          den.batteries.define-user
          den.batteries.primary-user
          (den.batteries.user-shell "fish")
        ];
        homeManager =
          { pkgs, ... }:
          {
            home.packages = [ pkgs.htop ];
          };
        provides.to-hosts.nixos = { pkgs, ... }: { };
      };
    };

  templateDefaults =
    { lib, den, ... }:
    {
      den.default.nixos.system.stateVersion = lib.mkDefault "25.11";
      den.default.homeManager.home.stateVersion = lib.mkDefault "25.11";
      den.schema.user.classes = lib.mkDefault [ "homeManager" ];
      den.schema.host.includes = [ den.batteries.mutual-provider ];
      den.aspects.igloo.nixos = {
        boot.loader.grub.enable = false;
        fileSystems."/".device = "/dev/fake";
        fileSystems."/".fsType = "auto";
      };
    };

  templateVm =
    { den, ... }:
    {
      den.aspects.igloo.includes = [ (den.batteries.tty-autologin "tux") ];
    };

  baseModules = [
    templateHosts
    templateIgloo
    templateTux
    templateDefaults
    templateVm
  ];

  hasPkg = name: pkgs: builtins.any (p: lib.getName p == name) pkgs;
in
{
  flake.tests.docs-tutorial-default = {
    test-host-and-user-config =
      let
        cfg = evaluate baseModules;
        igloo = cfg.flake.nixosConfigurations.igloo.config;
        tuxOs = igloo.users.users.tux;
        tuxHm = igloo.home-manager.users.tux;
      in
      {
        expr = {
          stateVersion = igloo.system.stateVersion;
          grubDisabled = igloo.boot.loader.grub.enable;
          fakeRoot = igloo.fileSystems."/".device;
          hasHello = hasPkg "hello" igloo.environment.systemPackages;
          tuxNormalUser = tuxOs.isNormalUser;
          tuxHome = tuxOs.home;
          tuxGroups = tuxOs.extraGroups;
          tuxShell = lib.getName tuxOs.shell;
          osFishEnabled = igloo.programs.fish.enable;
          hmUsername = tuxHm.home.username;
          hmHomeDir = tuxHm.home.homeDirectory;
          hmStateVersion = tuxHm.home.stateVersion;
          hmFishEnabled = tuxHm.programs.fish.enable;
          hmHasVim = hasPkg "vim" tuxHm.home.packages;
          hmHasHtop = hasPkg "htop" tuxHm.home.packages;
        };
        expected = {
          stateVersion = "25.11";
          grubDisabled = false;
          fakeRoot = "/dev/fake";
          hasHello = true;
          tuxNormalUser = true;
          tuxHome = "/home/tux";
          tuxGroups = [
            "wheel"
            "networkmanager"
          ];
          tuxShell = "fish";
          osFishEnabled = true;
          hmUsername = "tux";
          hmHomeDir = "/home/tux";
          hmStateVersion = "25.11";
          hmFishEnabled = true;
          hmHasVim = true;
          hmHasHtop = true;
        };
      };

    test-vm-tty-autologin =
      let
        cfg = evaluate baseModules;
        execStart =
          cfg.flake.nixosConfigurations.igloo.config.systemd.services."getty@tty1".serviceConfig.ExecStart;
      in
      {
        expr = builtins.any (s: lib.hasInfix "--autologin tux" s) execStart;
        expected = true;
      };

    test-mutual-provider-to-hosts =
      let
        evalWith =
          excludeMutual:
          evaluate (
            baseModules
            ++ [
              (
                { den, ... }:
                {
                  den.migrations.user-host-content.acknowledged = true;
                  den.aspects.tux.provides.to-hosts.nixos.environment.etc.from-tux.text = "hello";
                  den.aspects.igloo.excludes = lib.optional excludeMutual den.batteries.mutual-provider;
                }
              )
            ]
          );
      in
      {
        expr = {
          withMutualProvider =
            (evalWith false).flake.nixosConfigurations.igloo.config.environment.etc.from-tux.text;
          withoutMutualProvider =
            (evalWith true).flake.nixosConfigurations.igloo.config.environment.etc ? from-tux;
        };
        expected = {
          withMutualProvider = "hello";
          withoutMutualProvider = false;
        };
      };

    test-state-version-override =
      let
        cfg = evaluate (
          baseModules
          ++ [
            {
              den.hosts.x86_64-linux.old-server = { };
              den.aspects.old-server.nixos.system.stateVersion = "23.11";
            }
          ]
        );
      in
      {
        expr = {
          igloo = cfg.flake.nixosConfigurations.igloo.config.system.stateVersion;
          oldServer = cfg.flake.nixosConfigurations.old-server.config.system.stateVersion;
        };
        expected = {
          igloo = "25.11";
          oldServer = "23.11";
        };
      };

    test-nh-packages =
      let
        cfg = evaluate (
          baseModules
          ++ [
            {
              den.hosts.x86_64-linux.ext.class = "external";
            }
          ]
        );
        pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
        nhPkgs = cfg.den.lib.nh.denPackages { fromFlake = true; } pkgs;
      in
      {
        expr = builtins.attrNames nhPkgs;
        expected = [ "igloo" ];
      };
  };
}
