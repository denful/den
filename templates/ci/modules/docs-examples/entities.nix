{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  output = cfg: name: cfg.flake.nixosConfigurations.${name}.config;
  basic = evaluate [
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.hosts.aarch64-darwin.mac = { };
      den.hosts.x86_64-linux.router.class = "external";
      den.homes.x86_64-linux."tux@igloo" = { };
      den.users.tux.editor = "vim";
      den.users.unplaced.editor = "nano";
    }
  ];
  candidates = evaluate [
    (
      { den, ... }:
      {
        den.default.includes = [ den.batteries.define-user ];
        den.default.homeManager.home.stateVersion = "25.11";
        den.default.nixos.system.stateVersion = "25.11";
        den.hosts.x86_64-linux.igloo.users.tux.classes = [ "homeManager" ];
        den.hosts.x86_64-linux.laptop.users.tux.classes = [ "homeManager" ];
        den.homes.x86_64-linux.tux = { };
        den.homes.x86_64-linux."tux@igloo" = { };
        den.aspects.tux.homeManager.home.sessionVariables.BASE = "yes";
        den.aspects."tux@igloo".homeManager.home.sessionVariables.QUALIFIED = "yes";
        den.aspects.igloo.tux.homeManager.home.sessionVariables.NESTED = "yes";
      }
    )
  ];
  classify =
    cfg:
    builtins.attrNames (
      builtins.intersectAttrs {
        BASE = null;
        QUALIFIED = null;
        NESTED = null;
      } cfg.home.sessionVariables
    );
  schema = evaluate [
    (
      { den, lib, ... }:
      {
        den.schema.conf.options.datacenter = lib.mkOption {
          type = lib.types.str;
          default = "eu-west";
        };
        den.default.nixos.system.stateVersion = "25.11";
        den.hosts.x86_64-linux.igloo = {
          datacenter = "eu-central";
          gpu = "nvidia";
          users.tux = { };
        };
        den.hosts.x86_64-linux.laptop = { };
        den.homes.x86_64-linux.tux = { };
        den.policies.mark-site =
          { host, ... }:
          [
            (den.lib.policy.include { nixos.environment.variables.DATACENTER = host.datacenter; })
          ];
        den.schema.host.includes = [ den.policies.mark-site ];
        den.aspects.video =
          { host, ... }:
          lib.optionalAttrs ((host.gpu or null) == "nvidia") {
            nixos.services.xserver.videoDrivers = [ "nvidia" ];
          };
        den.aspects.igloo.includes = [ den.aspects.video ];
        den.aspects.laptop.includes = [ den.aspects.video ];
      }
    )
  ];
in
{
  flake.tests.docs-entities = {
    # An entity's aspect can be a function nested under another aspect's key;
    # Den calls it with the entity's arguments.
    test-nested-function-as-entity-aspect = {
      expr =
        (output (evaluate [
          (
            { den, lib, ... }:
            {
              den.default.nixos.system.stateVersion = "25.11";
              den.hosts.x86_64-linux.igloo.users.tux = { };
              den.schema.user =
                { user, ... }:
                {
                  aspect = lib.mkDefault den.aspects.people.users.${user.userName};
                };
              den.aspects.people.users.tux =
                { host, user }:
                {
                  user.description = "${user.userName} on ${host.name}";
                };
            }
          )
        ]) "igloo").users.users.tux.description;
      expected = "tux on igloo";
    };
    test-entity-records = {
      expr = {
        hostClass = basic.den.hosts.x86_64-linux.igloo.class;
        darwinClass = basic.den.hosts.aarch64-darwin.mac.class;
        externalOutput = basic.den.hosts.x86_64-linux.router.intoAttr;
        externalEmitted = basic.flake.nixosConfigurations ? router;
        registrySetting = basic.den.hosts.x86_64-linux.igloo.users.tux.editor;
        unattached = basic.den.aspects ? unplaced;
        classes = basic.den.hosts.x86_64-linux.igloo.users.tux.classes;
        home =
          let
            h = basic.den.homes.x86_64-linux."tux@igloo";
          in
          {
            inherit (h)
              name
              userName
              hostName
              class
              ;
          };
      };
      expected = {
        hostClass = "nixos";
        darwinClass = "darwin";
        externalOutput = [ ];
        externalEmitted = false;
        registrySetting = "vim";
        unattached = false;
        classes = [ "user" ];
        home = {
          name = "tux@igloo";
          userName = "tux";
          hostName = "igloo";
          class = "homeManager";
        };
      };
    };

    test-candidate-lookup = {
      expr = {
        igloo = classify (output candidates "igloo").home-manager.users.tux;
        laptop = classify (output candidates "laptop").home-manager.users.tux;
        boundHome = classify candidates.flake.homeConfigurations."tux@igloo".config;
        plainHome = classify candidates.flake.homeConfigurations.tux.config;
      };
      expected = {
        igloo = [
          "BASE"
          "NESTED"
          "QUALIFIED"
        ];
        laptop = [ "BASE" ];
        boundHome = [
          "BASE"
          "QUALIFIED"
        ];
        plainHome = [ "BASE" ];
      };
    };

    test-schema-metadata-and-activation = {
      expr = {
        defaults = [
          schema.den.hosts.x86_64-linux.laptop.datacenter
          schema.den.hosts.x86_64-linux.igloo.users.tux.datacenter
          schema.den.homes.x86_64-linux.tux.datacenter
        ];
        sites = map (n: (output schema n).environment.variables.DATACENTER) [
          "igloo"
          "laptop"
        ];
        driver = (output schema "igloo").services.xserver.videoDrivers;
        otherDriver = builtins.elem "nvidia" (output schema "laptop").services.xserver.videoDrivers;
      };
      expected = {
        defaults = [
          "eu-west"
          "eu-west"
          "eu-west"
        ];
        sites = [
          "eu-central"
          "eu-west"
        ];
        driver = [ "nvidia" ];
        otherDriver = false;
      };
    };

    test-entity-kind-registration = {
      expr =
        let
          cfg = evaluate [
            (
              { den, lib, ... }:
              {
                config.den.schema.empty.includes = [ ];
                config.den.schema.site.config.datacenter = "eu-west";
                config.den.schema.rack.options.label = lib.mkOption { type = lib.types.str; };
                options.racks = den.lib.schema.mkInstanceRegistry { } den.schema.rack;
                config.racks.lab.label = "lab";
              }
            )
          ];
        in
        {
          empty = cfg.den.schema.empty.isEntity;
          configMakesEntity = cfg.den.schema.site.isEntity;
          rack = cfg.den.schema.rack.isEntity;
          label = cfg.racks.lab.label;
          identity = cfg.racks.lab ? id_hash;
          resolution = cfg.racks.lab ? resolved;
          automaticRegistry = cfg.den ? racks;
        };
      expected = {
        empty = false;
        configMakesEntity = true;
        rack = true;
        label = "lab";
        identity = true;
        resolution = true;
        automaticRegistry = false;
      };
    };

    test-strict-rejects-unknown-host-field = {
      expr =
        (evaluate [
          {
            den.schema.host.isStrict = true;
            den.hosts.x86_64-linux.igloo.gpu = "nvidia";
          }
        ]).den.hosts.x86_64-linux.igloo.hostName;
      expectedError = {
        type = "ThrownError";
        msg = "not declared on host";
      };
    };

    test-strict-accepts-declared-host-field = {
      expr =
        (evaluate [
          {
            den.schema.host.isStrict = true;
            den.schema.host.options.gpu = lib.mkOption { type = lib.types.str; };
            den.hosts.x86_64-linux.igloo.gpu = "nvidia";
          }
        ]).den.hosts.x86_64-linux.igloo.gpu;
      expected = "nvidia";
    };
  };
}
