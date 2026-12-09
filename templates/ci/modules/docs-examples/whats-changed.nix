# Backs the current-main snippets and upgrade behaviours in
# docs/src/content/docs/getting-started/whats-changed.mdx.
{ inputs, lib, ... }:
let
  evalReal =
    mod:
    lib.evalModules {
      specialArgs = {
        inherit inputs;
      };
      modules = [
        inputs.den.flakeModule
        mod
      ];
    };
in
{
  flake.tests.docs-whats-changed = {
    test-from-03-and-pre03-noop =
      let
        from03 = evalReal (
          { den, ... }:
          let
            my-aspect.nixos.networking.hostName = "from-my-aspect";
          in
          {
            den.hosts.x86_64-linux.igloo = { };
            den.default.nixos.system.stateVersion = "25.05";
            den.aspects.igloo.includes = [ my-aspect ];
          }
        );
        pre03 = evalReal (
          { den, ... }:
          let
            my-aspect.nixos.networking.hostName = "from-my-aspect";
          in
          {
            den.hosts.x86_64-linux.igloo = { };
            den.default.host.nixos.networking.hostName = "from-default-host";
            den.aspects.igloo._.host.includes = [ my-aspect ];
          }
        );
      in
      {
        expr = {
          from03StateVersion = from03.config.flake.nixosConfigurations.igloo.config.system.stateVersion;
          from03HostName = from03.config.flake.nixosConfigurations.igloo.config.networking.hostName;
          # Pre-0.3 nested forms evaluate without error and silently do nothing.
          pre03HostName = pre03.config.flake.nixosConfigurations.igloo.config.networking.hostName;
        };
        expected = {
          from03StateVersion = "25.05";
          from03HostName = "from-my-aspect";
          pre03HostName = "nixos";
        };
      };

    test-from-09-context-args =
      let
        res = evalReal (
          { den, ... }:
          {
            den.hosts.x86_64-linux.igloo.users.tux.classes = [ "homeManager" ];
            den.default.nixos.system.stateVersion = "25.11";
            den.default.homeManager.home.stateVersion = "25.11";
            den.aspects.igloo.includes = [
              (
                { host }:
                {
                  nixos.networking.hostName = host.name;
                }
              )
              (
                { host, user }:
                {
                  homeManager.home.username = user.userName;
                }
              )
            ];
          }
        );
      in
      {
        expr = {
          hostName = res.config.flake.nixosConfigurations.igloo.config.networking.hostName;
          username = res.config.flake.nixosConfigurations.igloo.config.home-manager.users.tux.home.username;
        };
        expected = {
          hostName = "igloo";
          username = "tux";
        };
      };

    test-from-012-schema-conf =
      let
        res = evalReal (
          { lib, ... }:
          {
            den.schema.conf.options.capabilities.docker = lib.mkEnableOption "docker";
            den.hosts.x86_64-linux.igloo.capabilities.docker = true;
            den.hosts.x86_64-linux.iceberg = { };
          }
        );
      in
      {
        expr = {
          igloo = res.config.den.hosts.x86_64-linux.igloo.capabilities.docker;
          iceberg = res.config.den.hosts.x86_64-linux.iceberg.capabilities.docker;
        };
        expected = {
          igloo = true;
          iceberg = false;
        };
      };

    test-017-underscore-direct-children-only =
      let
        res = evalReal (
          { den, ... }:
          {
            den.hosts.x86_64-linux.igloo = { };
            den.hosts.x86_64-linux.iceberg = { };
            den.aspects.dev.a.nixos.environment.variables.DIRECT_A = "1";
            den.aspects.dev.b.nixos.environment.variables.DIRECT_B = "1";
            den.aspects.prov.provides.a.nixos.environment.variables.PROV_A = "1";
            den.aspects.igloo.includes = [ den.aspects.dev._ ];
            den.aspects.iceberg.includes = [ den.aspects.prov._ ];
          }
        );
        iglooVars = res.config.flake.nixosConfigurations.igloo.config.environment.variables;
        icebergVars = res.config.flake.nixosConfigurations.iceberg.config.environment.variables;
      in
      {
        expr = {
          directA = iglooVars ? DIRECT_A;
          directB = iglooVars ? DIRECT_B;
          providesA = icebergVars ? PROV_A;
        };
        expected = {
          directA = true;
          directB = true;
          providesA = false;
        };
      };

    test-upgrade-user-classes-default =
      let
        defaultRes = evalReal (
          { ... }:
          {
            den.hosts.x86_64-linux.igloo.users.tux = { };
          }
        );
        overrideRes = evalReal (
          { lib, ... }:
          {
            den.schema.user.classes = lib.mkDefault [ "homeManager" ];
            den.hosts.x86_64-linux.igloo.users.tux = { };
            den.default.nixos.system.stateVersion = "25.11";
            den.default.homeManager.home.stateVersion = "25.11";
            den.aspects.tux.homeManager.programs.git.enable = true;
          }
        );
      in
      {
        expr = {
          realDefault = defaultRes.config.den.hosts.x86_64-linux.igloo.users.tux.classes;
          overridden = overrideRes.config.den.hosts.x86_64-linux.igloo.users.tux.classes;
          gitEnabled =
            overrideRes.config.flake.nixosConfigurations.igloo.config.home-manager.users.tux.programs.git.enable;
        };
        expected = {
          realDefault = [ "user" ];
          overridden = [ "homeManager" ];
          gitEnabled = true;
        };
      };
  };
}
