# The examples in docs/src/content/docs/explanation/crossing-scopes.mdx that no
# other cell evaluates exactly. Each cell is the page's snippet.
{ denTest, lib, ... }:
let
  migration = den: {
    den.hosts.x86_64-linux.igloo.users.tux = { };
    den.schema.host.includes = [
      den.batteries.user-aspects
      den.batteries.mutual-provider
    ];
    den.aspects.tux = {
      nixos.boot.kernelModules = [ "own" ];
      provides.to-hosts.nixos.boot.kernelModules = [ "provided" ];
    };
  };
  mods = igloo: builtins.filter (m: m == "own" || m == "provided") igloo.boot.kernelModules;
in
{
  flake.tests.docs-crossing-scopes = {
    # A host that includes both batteries receives a user's own host-class
    # content and what it provides to its hosts.
    test-both-batteries-deliver = denTest (
      { den, igloo, ... }:
      {
        imports = [ (migration den) ];
        expr = mods igloo;
        expected = [
          "own"
          "provided"
        ];
      }
    );
    # Without the batteries, both stay with the user.
    test-without-batteries-nothing-crosses = denTest (
      { igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.tux = {
          nixos.boot.kernelModules = [ "own" ];
          provides.to-hosts.nixos.boot.kernelModules = [ "provided" ];
        };
        expr = mods igloo;
        expected = [ ];
      }
    );
    test-exclude-mutual-provider = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.host.includes = [ den.batteries.mutual-provider ];
        den.aspects.tux.provides.to-hosts.nixos.environment.etc.prov.text = "x";
        den.aspects.igloo.excludes = [ den.batteries.mutual-provider ];
        expr = igloo.environment.etc ? prov;
        expected = false;
      }
    );
  };
}
