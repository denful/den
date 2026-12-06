# The standalone-home example in docs/src/content/docs/guides/user-registry.mdx.
{ denTest, lib, ... }:
{
  flake.tests.docs-user-registry-homes = {

    test-guide-example = denTest (
      { den, ... }:
      {
        den.schema.user.imports = [
          {
            options.shell = lib.mkOption {
              type = lib.types.str;
              default = "bash";
            };
          }
        ];
        den.users.tux.shell = lib.mkDefault "zsh";
        den.hosts.x86_64-linux.igloo.users.tux.shell = "fish";
        den.homes.x86_64-linux.tux = { };
        den.homes.x86_64-linux."tux@igloo" = { };
        den.homes.x86_64-linux.alice = { };
        expr = lib.mapAttrs (_: home: {
          inherit (home.user) shell classes;
          host = if home.user.host == null then null else home.user.host.name;
        }) den.homes.x86_64-linux;
        expected = {
          tux = {
            shell = "zsh";
            classes = [ "homeManager" ];
            host = null;
          };
          "tux@igloo" = {
            shell = "fish";
            inherit (den.hosts.x86_64-linux.igloo.users.tux) classes;
            host = "igloo";
          };
          alice = {
            shell = "bash";
            classes = [ "homeManager" ];
            host = null;
          };
        };
      }
    );
  };
}
