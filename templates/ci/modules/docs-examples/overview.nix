# Backs docs/src/content/docs/overview.mdx ("How Den helps"): modules/shell.nix
# as printed, on laptop and desktop where alice already uses Home Manager.
{ inputs, lib, ... }:
let
  # modules/shell.nix, as the page prints it.
  shell =
    { den, ... }:
    {
      den.aspects.shared-shell.homeManager.programs.bash = {
        enable = true;
        shellAliases.ll = "ls -l";
      };
      den.aspects."alice@laptop".includes = [ den.aspects.shared-shell ];
      den.aspects."alice@desktop".includes = [ den.aspects.shared-shell ];
      den.aspects."alice@laptop".homeManager.programs.bash.historySize = 5000;
    };

  hosts = {
    den.default.nixos.system.stateVersion = "25.11";
    den.default.homeManager.home.stateVersion = "25.11";
    den.hosts.x86_64-linux.laptop.users.alice.classes = [ "homeManager" ];
    den.hosts.x86_64-linux.desktop.users.alice.classes = [ "homeManager" ];
  };

  bash =
    name:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        hosts
        shell
      ];
    }).config.flake.nixosConfigurations.${name}.config.home-manager.users.alice.programs.bash;

  observe = b: {
    inherit (b) enable historySize;
    ll = b.shellAliases.ll;
  };
in
{
  flake.tests.docs-overview = {
    # Same alias on both machines; only the laptop changes the history size.
    test-shared-shell = {
      expr = {
        laptop = observe (bash "laptop");
        desktop = observe (bash "desktop");
      };
      expected = {
        laptop = {
          enable = true;
          historySize = 5000;
          ll = "ls -l";
        };
        desktop = {
          enable = true;
          historySize = 10000;
          ll = "ls -l";
        };
      };
    };
  };
}
