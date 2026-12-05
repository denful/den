# `os` content reaches a custom OS class only when the class opts in with
# `den.classes.<name>.receivesOs` (#718).
{ denTest, ... }:
let
  # Evaluate a systemManager host's resolved modules into a freeform config.
  smConfig =
    {
      den,
      lib,
      config,
    }:
    (lib.evalModules {
      modules =
        (den.lib.aspects.resolve "systemManager" (
          den.lib.resolveEntity "host" { host = config.den.hosts.x86_64-linux.sm; }
        )).imports
        ++ [ { config._module.freeformType = lib.types.lazyAttrsOf lib.types.anything; } ];
    }).config;
in
{
  flake.tests.c3.os-class-custom = {

    test-custom-class-without-opt-in-gets-no-os = denTest (
      {
        den,
        lib,
        config,
        ...
      }:
      let
        cfg = smConfig { inherit den lib config; };
      in
      {
        den.classes.systemManager.description = "system-manager configuration";
        den.hosts.x86_64-linux.sm = {
          class = "systemManager";
          intoAttr = [ ];
        };
        den.aspects.sm = {
          os.fromOs = "os";
          systemManager.own = "own";
        };
        expr = {
          own = cfg.own;
          os = cfg ? fromOs;
        };
        expected = {
          own = "own";
          os = false;
        };
      }
    );

    test-custom-class-with-opt-in-gets-os = denTest (
      {
        den,
        lib,
        config,
        ...
      }:
      let
        cfg = smConfig { inherit den lib config; };
      in
      {
        den.classes.systemManager = {
          description = "system-manager configuration";
          receivesOs = true;
        };
        den.hosts.x86_64-linux.sm = {
          class = "systemManager";
          intoAttr = [ ];
        };
        den.aspects.sm = {
          os.fromOs = "os";
          systemManager.own = "own";
        };
        expr = {
          own = cfg.own;
          os = cfg.fromOs;
        };
        expected = {
          own = "own";
          os = "os";
        };
      }
    );

    test-nixos-and-darwin-receive-os-by-default = denTest (
      {
        den,
        igloo,
        apple,
        ...
      }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.hosts.aarch64-darwin.apple = { };
        den.aspects.igloo.os.networking.hostName = "from-os";
        den.aspects.apple.os.networking.hostName = "from-os";
        expr = {
          flags = [
            den.classes.nixos.receivesOs
            den.classes.darwin.receivesOs
          ];
          nixos = igloo.networking.hostName;
          darwin = apple.networking.hostName;
        };
        expected = {
          flags = [
            true
            true
          ];
          nixos = "from-os";
          darwin = "from-os";
        };
      }
    );

    # A user's os content reaches an opted-in custom host as it reaches a
    # nixos host, both accepting their users through user-aspects (#694).
    test-user-os-routes-to-opted-in-class = denTest (
      {
        den,
        lib,
        config,
        igloo,
        ...
      }:
      let
        cfg = smConfig { inherit den lib config; };
      in
      {
        den.schema.host.includes = [ den.batteries.user-aspects ];
        den.classes.systemManager = {
          description = "system-manager configuration";
          receivesOs = true;
        };
        den.hosts.x86_64-linux.sm = {
          class = "systemManager";
          intoAttr = [ ];
          users.tux = { };
        };
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.tux.os.environment.variables.FROM_USER_OS = "tux";
        expr = {
          systemManager = cfg.environment.variables.FROM_USER_OS;
          nixos = igloo.environment.variables.FROM_USER_OS;
        };
        expected = {
          systemManager = "tux";
          nixos = "tux";
        };
      }
    );
  };
}
