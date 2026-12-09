# The standalone-home example in docs/src/content/docs/hosts-and-users/shared-users.mdx.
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

    # Registry-built home users keep [ home.class ] regardless of den.users.<n>.classes,
    # bind a declared host even when it doesn't list the user, and use a { name; system; }
    # stand-in for undeclared hosts.
    test-registry-classes-and-unlisted-host-home = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.users.tux = {
          classes = [ "hjem" ];
          shell = "zsh";
        };
        den.homes.x86_64-linux.tux = { };
        den.homes.x86_64-linux."tux@igloo" = { };
        den.homes.x86_64-linux."tux@unknown" = { };

        expr = {
          plainClasses = den.homes.x86_64-linux.tux.user.classes;
          unlistedHostName = den.homes.x86_64-linux."tux@igloo".user.host.name;
          unlistedHostClasses = den.homes.x86_64-linux."tux@igloo".user.classes;
          unlistedHostShell = den.homes.x86_64-linux."tux@igloo".user.shell;
          synthHost = den.homes.x86_64-linux."tux@unknown".user.host;
          iglooUsers = builtins.attrNames den.hosts.x86_64-linux.igloo.users;
        };
        expected = {
          plainClasses = [ "homeManager" ];
          unlistedHostName = "igloo";
          unlistedHostClasses = [ "homeManager" ];
          unlistedHostShell = "zsh";
          synthHost = {
            name = "unknown";
            system = "x86_64-linux";
          };
          iglooUsers = [ ];
        };
      }
    );

    # On a plain home (host == null), a declared field in a function-form registry entry
    # reads cleanly when it doesn't touch `host`, and guarding `host.name or null` is safe.
    test-function-entry-on-plain-home = denTest (
      { den, ... }:
      {
        den.schema.user.imports = [
          {
            options.ok = lib.mkOption {
              type = lib.types.str;
              default = "default";
            };
            options.motd = lib.mkOption {
              type = lib.types.str;
              default = "default";
            };
          }
        ];
        den.users.tux =
          { host, ... }:
          {
            ok = "yes";
            motd = "host=${toString (host.name or null)}";
          };
        den.homes.x86_64-linux.tux = { };

        expr = {
          ok = den.homes.x86_64-linux.tux.user.ok;
          motd = den.homes.x86_64-linux.tux.user.motd;
        };
        expected = {
          ok = "yes";
          motd = "host=";
        };
      }
    );
  };
}
