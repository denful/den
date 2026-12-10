# den.lib.nh wrappers: each system's set holds only that system's hosts and
# homes, and each wrapper names the output den publishes, `name@system` when a
# name is on two systems.
{
  denTest,
  lib,
  inputs,
  ...
}:
let
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
  # The nh target in a wrapper's script: `-c <name>` for a home, `.#<attr>` for a host.
  target =
    a:
    let
      m = builtins.match ''.*exec nh [a-z]+ "\$action" ([^ ]+)( -c ([^ ]+))?.*'' a.text;
    in
    if lib.elemAt m 2 != null then lib.elemAt m 2 else lib.elemAt m 0;
  view =
    apps:
    map (a: {
      inherit (a) name;
      target = target a;
    }) apps;
in
{
  flake.tests.nh-wrappers = {

    test-same-name-homes = denTest (
      { config, den, ... }:
      {
        den.homes.x86_64-linux.tux = { };
        den.homes.aarch64-linux.tux = { };
        expr = {
          apps = view (den.lib.nh.homeApps { } pkgs);
          published = lib.hasAttr "tux@x86_64-linux" config.flake.homeConfigurations;
        };
        expected = {
          apps = [
            {
              name = "tux";
              target = "tux@x86_64-linux";
            }
          ];
          published = true;
        };
      }
    );

    test-same-name-hosts = denTest (
      { config, den, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.hosts.aarch64-linux.igloo = { };
        expr = {
          apps = view (den.lib.nh.hostApps { } pkgs);
          published = lib.hasAttr "igloo@x86_64-linux" config.flake.nixosConfigurations;
        };
        expected = {
          apps = [
            {
              name = "igloo";
              target = ".#nixosConfigurations.igloo@x86_64-linux";
            }
          ];
          published = true;
        };
      }
    );

    # A name on one system keeps its plain output name.
    test-unique-names = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.homes.x86_64-linux.tux = { };
        den.homes.aarch64-linux.pingu = { };
        expr = view (den.lib.nh.denApps { } pkgs);
        expected = [
          {
            name = "igloo";
            target = ".#nixosConfigurations.igloo";
          }
          {
            name = "tux";
            target = "tux";
          }
        ];
      }
    );
  };
}
