# Backs docs/src/content/docs/internals/resolution-pipeline.mdx. Cells evaluate on
# den's real defaults (plain evalModules, transition defaults on) plus the
# page's printed shared setup.
{ inputs, lib, ... }:
let
  shared = {
    den.default.nixos.system.stateVersion = "25.11";
    den.default.homeManager.home.stateVersion = "25.11";
    den.hosts.x86_64-linux.igloo.users = {
      tux.classes = [
        "user"
        "homeManager"
      ];
      pingu = { };
    };
    den.homes.x86_64-linux.solo = { };
  };
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        shared
        (
          { den, ... }:
          {
            den.default.includes = [ den.batteries.define-user ];
          }
        )
      ]
      ++ modules;
    }).config;
  igloo = cfg: cfg.flake.nixosConfigurations.igloo.config;
  solo = cfg: cfg.flake.homeConfigurations.solo.config;
  var = home: name: home.home.sessionVariables.${name} or null;
in
{
  flake.tests.docs-context-pipeline = {
    test-outputs = {
      expr =
        let
          cfg = evaluate [
            {
              den.hosts.x86_64-linux.router.class = "external";
              den.hosts.x86_64-linux.hidden.intoAttr = [ ];
              den.homes.x86_64-linux.hidden-home.intoAttr = [ ];
            }
          ];
        in
        {
          systems = cfg.den.systems;
          nixos = builtins.attrNames cfg.flake.nixosConfigurations;
          homes = builtins.attrNames cfg.flake.homeConfigurations;
          hmUsers = builtins.attrNames (igloo cfg).home-manager.users;
        };
      expected = {
        systems = [ "x86_64-linux" ];
        nixos = [ "igloo" ];
        homes = [ "solo" ];
        hmUsers = [ "tux" ];
      };
    };

    test-user-scope-and-direct-child = {
      expr =
        let
          cfg = evaluate [
            {
              den.aspects.tux.user.description = "tux's own";
              den.aspects.igloo.tux.user.extraGroups = [ "from-host-child" ];
            }
          ];
          u = (igloo cfg).users.users;
        in
        {
          tuxDescription = u.tux.description;
          tuxChild = builtins.elem "from-host-child" u.tux.extraGroups;
          pinguChild = builtins.elem "from-host-child" u.pingu.extraGroups;
        };
      expected = {
        tuxDescription = "tux's own";
        tuxChild = true;
        pinguChild = false;
      };
    };

    test-default-in-every-scope = {
      expr =
        let
          cfg = evaluate [
            {
              den.default.nixos.environment.etc.from-default.text = "host";
              den.default.homeManager.home.sessionVariables.FROM_DEFAULT = "home";
            }
          ];
        in
        {
          host = (igloo cfg).environment.etc.from-default.text;
          hostedHome = var (igloo cfg).home-manager.users.tux "FROM_DEFAULT";
          standaloneHome = var (solo cfg) "FROM_DEFAULT";
        };
      expected = {
        host = "host";
        hostedHome = "home";
        standaloneHome = "home";
      };
    };

    test-dedup-named-only = {
      expr =
        let
          cfg = evaluate [
            (
              { den, lib, ... }:
              {
                den.aspects.marks-option.nixos.options.marks = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                };
                den.aspects.shared = {
                  nixos.marks = [ "named" ];
                  homeManager.home.sessionVariables.SHARED = "x";
                };
                den.aspects.a.includes = [ den.aspects.shared ];
                den.aspects.b.includes = [ den.aspects.shared ];
                den.aspects.igloo.includes = [
                  den.aspects.marks-option
                  den.aspects.a
                  den.aspects.b
                  { nixos.marks = [ "anon" ]; }
                  { nixos.marks = [ "anon" ]; }
                ];
                den.aspects.tux.includes = [ den.aspects.shared ];
                den.aspects.solo.includes = [ den.aspects.shared ];
              }
            )
          ];
        in
        {
          host = lib.sort (a: b: a < b) (igloo cfg).marks;
          tux = var (igloo cfg).home-manager.users.tux "SHARED";
          solo = var (solo cfg) "SHARED";
        };
      expected = {
        host = [
          "anon"
          "anon"
          "named"
        ];
        tux = "x";
        solo = "x";
      };
    };

    test-instance-and-user-schema-includes = {
      expr =
        let
          cfg = evaluate [
            {
              den.hosts.x86_64-linux.igloo.includes = [ { nixos.environment.etc.instance.text = "igloo only"; } ];
              den.schema.user.includes = [ { user.extraGroups = [ "every-user" ]; } ];
            }
          ];
          u = (igloo cfg).users.users;
        in
        {
          instance = (igloo cfg).environment.etc.instance.text;
          tux = builtins.elem "every-user" u.tux.extraGroups;
          pingu = builtins.elem "every-user" u.pingu.extraGroups;
        };
      expected = {
        instance = "igloo only";
        tux = true;
        pingu = true;
      };
    };

    test-home-context = {
      expr =
        let
          cfg = evaluate [
            (
              { den, ... }:
              {
                den.homes.x86_64-linux."tux@igloo" = { };
                den.aspects.host-marker =
                  { host, ... }:
                  {
                    homeManager.home.sessionVariables.HOST = host.name;
                  };
                den.aspects.solo.includes = [ den.aspects.host-marker ];
                den.aspects."tux@igloo".includes = [ den.aspects.host-marker ];
              }
            )
          ];
        in
        {
          plain = var (solo cfg) "HOST";
          bound = var cfg.flake.homeConfigurations."tux@igloo".config "HOST";
        };
      expected = {
        plain = null;
        bound = "igloo";
      };
    };
  };
}
