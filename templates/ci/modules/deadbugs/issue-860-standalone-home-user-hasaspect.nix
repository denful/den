# #860: `user.hasAspect` in a standalone home's class module threw: a plain
# home's user has no host, and a `user@host` home whose host isn't declared
# has a synthetic host with no aspect or class.
{ denTest, lib, ... }:
let
  probe =
    { home, config, ... }:
    {
      den.default.homeManager.home.stateVersion = "25.11";
      den.default.includes = [
        config.den._.define-user
        config.den.aspects.feature
        config.den.aspects.probe
      ];
      den.aspects.feature.homeManager = { };
      den.aspects.absent.homeManager = { };
      den.aspects.probe.homeManager =
        { user, ... }:
        {
          options.probe = lib.mkOption { type = lib.types.raw; };
          config.probe = {
            bare = user.hasAspect config.den.aspects.feature;
            forClass = user.hasAspect.forClass "homeManager" config.den.aspects.feature;
            absent = user.hasAspect config.den.aspects.absent;
          };
        };
      den.homes.x86_64-linux.${home} = { };
    };
  expected = {
    bare = true;
    forClass = true;
    absent = false;
  };
  mk =
    home:
    denTest (
      { config, ... }:
      {
        imports = [ (probe { inherit home config; }) ];
        expr = config.flake.homeConfigurations.${home}.config.probe;
        inherit expected;
      }
    );
in
{
  flake.tests.issue-860-standalone-home-user-hasaspect = {
    test-plain-home = mk "tux";
    test-home-on-undeclared-host = mk "tux@server";

    # A home's user answers by the same rule as a host user. Bare asks the
    # primary class: `user` for the host user, while a home's user takes the
    # home's class (`homeManager`), where the probe's content lands.
    test-parity-with-host-user = denTest (
      {
        config,
        igloo,
        lib,
        ...
      }:
      {
        imports = [
          (probe {
            home = "tux";
            inherit config;
          })
        ];
        den.homes.x86_64-linux."tux@server" = { };
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.user.classes = lib.mkDefault [
          "user"
          "homeManager"
        ];
        den.default.nixos = {
          system.stateVersion = "25.11";
          boot.loader.grub.enable = false;
          fileSystems."/".device = "/dev/fake";
        };
        expr = {
          host = igloo.home-manager.users.tux.probe;
          plain = config.flake.homeConfigurations.tux.config.probe;
          onServer = config.flake.homeConfigurations."tux@server".config.probe;
        };
        expected = {
          host = {
            bare = false;
            forClass = true;
            absent = false;
          };
          plain = expected;
          onServer = expected;
        };
      }
    );
  };
}
