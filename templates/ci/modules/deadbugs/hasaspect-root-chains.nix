# In-context hasAspect on a ROOT entity: another user's include chain counts
# only when that user's copy of a location lands in the root. igloo's own NixOS
# module asks host.hasAspect launcher; tux includes shared directly, pingu
# reaches shared through launcher, and `acceptOnly` limits whose host-class
# content lands.
{ denTest, lib, ... }:
let
  setup =
    acceptOnly:
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users = {
        tux = { };
        pingu = { };
      };
      den.aspects.shared.nixos.environment.etc."shared".text = "yes";
      den.aspects.launcher = {
        includes = [ den.aspects.shared ];
        nixos.environment.etc."launcher".text = "yes";
      };
      den.aspects.tux.includes = [ den.aspects.shared ];
      den.aspects.pingu.includes = [ den.aspects.launcher ];
      den.aspects.igloo = {
        includes = [ (den.batteries.user-aspects { users = acceptOnly; }) ];
        nixos =
          { host, ... }:
          {
            options.hostHasLauncher = lib.mkOption { type = lib.types.raw; };
            config.hostHasLauncher = host.hasAspect den.aspects.launcher;
          };
      };
    };
  read = igloo: {
    inContext = igloo.hostHasLauncher;
    launcherLanded = igloo.environment.etc ? "launcher";
  };
in
{
  flake.tests.hasaspect-root-chains = {
    # pingu's host-class content doesn't land: launcher isn't present on igloo.
    test-only-tux-accepted = denTest (
      { igloo, ... }:
      {
        imports = [ (setup [ "tux" ]) ];
        expr = read igloo;
        expected = {
          inContext = false;
          launcherLanded = false;
        };
      }
    );
    # Control: both accepted, pingu's launcher content lands on igloo.
    test-both-accepted = denTest (
      { igloo, ... }:
      {
        imports = [
          (setup [
            "tux"
            "pingu"
          ])
        ];
        expr = read igloo;
        expected = {
          inContext = true;
          launcherLanded = true;
        };
      }
    );
  };
}
