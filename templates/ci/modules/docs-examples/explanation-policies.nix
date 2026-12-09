{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  hostConfig = cfg: name: cfg.flake.nixosConfigurations.${name}.config;

  siteModule =
    { den, ... }:
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };
      den.hosts.x86_64-linux.iceberg = { };

      den.policies.label-site =
        { host, ... }:
        [
          (den.lib.policy.resolve { siteLabel = "site-${host.name}"; })
        ];
      den.aspects.site =
        { siteLabel, ... }:
        {
          nixos.environment.etc.site.text = siteLabel;
        };
      den.aspects.igloo.includes = [
        den.policies.label-site
        den.aspects.site
      ];
      den.aspects.iceberg.includes = [ den.aspects.site ];
    };

  deliveryModule =
    { den, ... }:
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };

      den.aspects.banner = {
        nixos.environment.etc.banner.text = "managed";
        includes = [ den.aspects.banner-details ];
      };
      den.aspects.banner-details.nixos.environment.etc.details.text = "from an include";

      den.policies.publish =
        { host, ... }:
        [
          (den.lib.policy.include den.aspects.banner)
          (den.lib.policy.provide {
            class = "nixos";
            module.environment.etc.notice.text = "from a module";
          })
        ];
      den.aspects.igloo.includes = [ den.policies.publish ];
    };

  graph =
    (evaluate [
      {
        den.systems = [ "x86_64-linux" ];
        den.hosts.x86_64-linux.igloo.users = {
          tux = { };
          pingu = { };
        };
        den.hosts.x86_64-linux.router.class = "external";
        den.homes.x86_64-linux.solo = { };
      }
    ]).den;
  system = {
    system = "x86_64-linux";
  };
  describe = e: {
    kind = e.__policyEffect;
    target = e.__targetKind or null;
  };
  publish =
    cfg:
    let
      inherit ((hostConfig cfg "igloo").environment) etc;
    in
    {
      banner = etc.banner.text or null;
      details = etc.details.text or null;
      notice = etc.notice.text;
    };
  conditional =
    form: predicate:
    (hostConfig (evaluate [
      (
        { den, ... }:
        {
          den.default.nixos.system.stateVersion = "25.11";
          den.hosts.x86_64-linux.igloo = { };
          den.aspects.marker.nixos.environment.etc.marker.text = "on";
          den.aspects.igloo.includes = [
            (den.lib.policy.when (_: predicate) (
              if form == "named" then
                den.aspects.marker
              else if form == "include" then
                den.lib.policy.include den.aspects.marker
              else
                { nixos.environment.etc.marker.text = "on"; }
            ))
          ];
        }
      )
    ]) "igloo").environment.etc.marker.text or null;

in
{
  flake.tests.docs-explanation-policies = {
    test-per-user-provides-to-registrant = {
      expr =
        let
          cfg = evaluate [
            (
              { den, ... }:
              {
                den.default.nixos.system.stateVersion = "25.11";
                den.hosts.x86_64-linux.igloo.users = {
                  tux = { };
                  pingu = { };
                };
                den.policies.per-user =
                  { host, user, ... }:
                  [
                    (den.lib.policy.provide {
                      class = "nixos";
                      module.environment.etc."first-${user.name}".text = "first";
                    })
                    (den.lib.policy.provide {
                      class = "nixos";
                      module.environment.etc."second-${user.name}".text = "second";
                    })
                  ];
                den.default.includes = [ den.policies.per-user ];
              }
            )
          ];
          inherit ((hostConfig cfg "igloo").environment) etc;
        in
        map (name: etc.${name}.text or null) [
          "first-pingu"
          "first-tux"
          "second-pingu"
          "second-tux"
        ];
      expected = [
        "first"
        "first"
        "second"
        "second"
      ];
    };

    test-named-include-dedup = {
      expr =
        let
          cfg = evaluate [
            (
              { den, lib, ... }:
              {
                den.default.nixos.system.stateVersion = "25.11";
                den.hosts.x86_64-linux.igloo = { };
                den.aspects.igloo.nixos.options.dedupProbe = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                };
                den.aspects.once.nixos.config.dedupProbe = [ "named" ];
                den.policies.duplicate =
                  { host, ... }:
                  [
                    (den.lib.policy.include den.aspects.once)
                    (den.lib.policy.include { nixos.config.dedupProbe = [ "anonymous" ]; })
                    (den.lib.policy.include { nixos.config.dedupProbe = [ "anonymous" ]; })
                  ];
                den.aspects.igloo.includes = [
                  den.aspects.once
                  den.aspects.once
                  den.policies.duplicate
                ];
              }
            )
          ];
        in
        lib.sort builtins.lessThan (hostConfig cfg "igloo").dedupProbe;
      expected = [
        "anonymous"
        "anonymous"
        "named"
      ];
    };

    test-conditional-include-forms = {
      expr =
        map
          (form: {
            on = conditional form true;
            off = conditional form false;
          })
          [
            "named"
            "inline"
            "include"
          ];
      expected = lib.replicate 3 {
        on = "on";
        off = null;
      };
    };

    test-built-in-graph = {
      expr = {
        systems = map (e: {
          inherit (e.value) system;
          target = e.__targetKind;
        }) (graph.policies.flake-to-systems.fn { });
        hosts = map describe (graph.policies.system-to-os-outputs.fn system);
        homes = map describe (graph.policies.system-to-hm-outputs.fn system);
        otherSystem = graph.policies.system-to-os-outputs.fn { system = "aarch64-linux"; };
        users = map (e: {
          inherit (e.value.user) name;
          target = e.__targetKind or null;
        }) (graph.policies.host-to-users.fn { host = graph.hosts.x86_64-linux.igloo; });
        emptyHost = graph.policies.host-to-users.fn { host = graph.hosts.x86_64-linux.router; };
      };
      expected = {
        systems = [
          {
            system = "x86_64-linux";
            target = "flake-system";
          }
        ];
        hosts = [
          {
            kind = "resolve";
            target = "host";
          }
          {
            kind = "instantiate";
            target = null;
          }
        ];
        homes = [
          {
            kind = "resolve";
            target = "home";
          }
          {
            kind = "instantiate";
            target = null;
          }
        ];
        otherSystem = [ ];
        users = [
          {
            name = "pingu";
            target = null;
          }
          {
            name = "tux";
            target = null;
          }
        ];
        emptyHost = [ ];
      };
    };

    test-scope-enrichment-and-missing-binding = {
      expr =
        let
          cfg = evaluate [ siteModule ];
        in
        map (name: (hostConfig cfg name).environment.etc.site.text or null) [
          "igloo"
          "iceberg"
        ];
      expected = [
        "site-igloo"
        null
      ];
    };

    test-include-and-provide = {
      expr = [
        (publish (evaluate [ deliveryModule ]))
        (publish (evaluate [
          deliveryModule
          (
            { den, ... }:
            {
              den.aspects.igloo.excludes = [ den.aspects.banner ];
            }
          )
        ]))
      ];
      expected = [
        {
          banner = "managed";
          details = "from an include";
          notice = "from a module";
        }
        {
          banner = null;
          details = null;
          notice = "from a module";
        }
      ];
    };
  };
}
