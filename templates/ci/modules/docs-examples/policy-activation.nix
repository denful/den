{ inputs, lib, ... }:
let
  checkConfig =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  hosts = {
    den.default.nixos.system.stateVersion = "25.11";
    den.hosts.x86_64-linux.igloo = { };
    den.hosts.x86_64-linux.iceberg = { };
  };
  os = cfg: name: cfg.flake.nixosConfigurations.${name}.config;
  marker = cfg: name: (os cfg name).environment.etc.policy-marker.text or null;
  registered =
    { den, ... }:
    {
      den.policies.mark =
        { host, ... }:
        [
          (den.lib.policy.include { nixos.environment.etc.policy-marker.text = host.name; })
        ];
    };
  activate =
    select:
    checkConfig [
      hosts
      registered
      ({ den, ... }: select den)
    ];
  kind = activate (den: {
    den.schema.host.includes = [ den.policies.mark ];
  });
  local = checkConfig [
    hosts
    (
      { den, ... }:
      {
        den.aspects.igloo = {
          policies.mark =
            { host, ... }:
            [
              (den.lib.policy.include { nixos.environment.etc.policy-marker.text = host.name; })
            ];
          includes = [ den.aspects.igloo.policies.mark ];
        };
        den.aspects.iceberg.policies.mark =
          { host, ... }:
          [
            (den.lib.policy.include { nixos.environment.etc.policy-marker.text = host.name; })
          ];
      }
    )
  ];
  withWrappers = activate (den: {
    den.hosts.x86_64-linux.igloo.enableMarker = true;
    den.schema.host.includes = [
      (den.lib.policy.when ({ host, ... }: host.enableMarker or false) (
        den.lib.policy.for den.hosts.x86_64-linux.igloo den.policies.mark
      ))
    ];
  });
  wrappers =
    name: excludes:
    activate (den: {
      den.aspects.igloo = {
        includes = [ (name den) ];
        inherit (excludes den) excludes;
      };
    });
  underParent = activate (den: {
    den.aspects.child.includes = [ den.policies.mark ];
    den.aspects.igloo = {
      excludes = [ den.policies.mark ];
      includes = [ den.aspects.child ];
    };
    den.aspects.iceberg.includes = [ den.aspects.child ];
  });
  excludesAt =
    late:
    checkConfig [
      hosts
      (
        { den, ... }:
        {
          den.aspects.tools.nixos.environment.etc.tools.text = "yes";
          den.policies.skip-tools =
            { host, ... }:
            [
              (den.lib.policy.exclude den.aspects.tools)
            ];
          den.policies.add-excluder =
            { host, ... }:
            [
              (den.lib.policy.include den.policies.skip-tools)
            ];
          den.aspects.igloo.includes = [
            den.aspects.tools
            (if late then den.policies.add-excluder else den.policies.skip-tools)
          ];
        }
      )
    ];
  enrich =
    enable:
    checkConfig [
      hosts
      (
        { den, ... }:
        {
          den.policies.prepare =
            { host, ... }:
            [
              (den.lib.policy.resolve { siteReady = true; })
            ];
          den.policies.use-site =
            { host, siteReady, ... }:
            [
              (den.lib.policy.include {
                nixos.environment.etc.site-ready.text = if siteReady then host.name else "waiting";
              })
            ];
          den.aspects.igloo.includes = [ den.policies.use-site ] ++ lib.optional enable den.policies.prepare;
        }
      )
    ];
  overwrite = checkConfig [
    hosts
    (
      { den, ... }:
      {
        den.policies.first =
          { host, ... }:
          [
            (den.lib.policy.resolve { stageValue = "initial"; })
          ];
        den.policies.change =
          { stageValue, ... }:
          [
            (den.lib.policy.resolve { stageValue = "updated"; })
          ];
        den.policies.observe =
          { stageValue, ... }:
          [
            (den.lib.policy.include { nixos.environment.etc.policy-value.text = stageValue; })
          ];
        den.aspects.igloo.includes = [
          den.policies.first
          den.policies.change
          den.policies.observe
          (
            { stageValue, ... }:
            {
              nixos.environment.etc.aspect-value.text = stageValue;
            }
          )
        ];
      }
    )
  ];
  chain =
    n:
    checkConfig [
      hosts
      (
        { den, ... }:
        let
          names = builtins.genList (i: "step-${toString i}") n;
          build =
            i:
            lib.setFunctionArgs (_: [ (den.lib.policy.resolve { "bound-${toString i}" = true; }) ]) (
              if i == 0 then { host = false; } else { "bound-${toString (i - 1)}" = false; }
            );
        in
        {
          den.policies = lib.genAttrs names (name: build (lib.toInt (lib.removePrefix "step-" name)));
          den.aspects.igloo.includes = map (name: den.policies.${name}) names;
        }
      )
    ];
  selfResolve =
    registerAgain:
    checkConfig [
      hosts
      (
        { den, ... }:
        {
          den.schema.rack = {
            isEntity = true;
            parent = "host";
          };
          den.policies.observe-rack =
            { host, rack, ... }:
            [
              (den.lib.policy.provide {
                class = host.class;
                receiver = host;
                module.environment.etc.observed-rack.text = rack.name;
              })
            ];
          den.policies.make-rack =
            {
              host,
              rack ? null,
              ...
            }:
            if rack == null then
              [
                (den.lib.policy.resolve.to.withIncludes "rack"
                  ([ den.policies.observe-rack ] ++ lib.optional registerAgain den.policies.make-rack)
                  {
                    rack = {
                      name = "lab";
                      id_hash = "rack:lab";
                    };
                  }
                )
              ]
            else
              [
                (den.lib.policy.provide {
                  class = host.class;
                  receiver = host;
                  module.environment.etc.policy-refired.text = rack.name;
                })
              ];
          den.aspects.igloo.includes = [ den.policies.make-rack ];
        }
      )
    ];

  perUser = checkConfig [
    hosts
    (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo.users = {
          tux = { };
          pingu = { };
        };
        den.migrations.user-host-content.acknowledged = true;
        den.policies.per-user =
          { host, user, ... }:
          [
            (den.lib.policy.provide {
              class = "nixos";
              receiver = host;
              module.boot.kernelModules = [ "u-${user.name}" ];
            })
          ];
        den.schema.host.includes = [ den.policies.per-user ];
      }
    )
  ];
  pair = activate (den: {
    den.policies.pair =
      { host, ... }:
      [
        (den.lib.policy.include { nixos.environment.etc.first.text = "yes"; })
        (den.lib.policy.include { nixos.environment.etc.second.text = "yes"; })
      ];
    den.aspects.igloo.includes = [ den.policies.pair ];
  });
in
{
  flake.tests.docs-policy-activation = {
    test-registry-and-inclusion = {
      expr =
        let
          cfg = checkConfig [
            hosts
            registered
          ];
        in
        {
          name = cfg.den.policies.mark.name;
          tagged = cfg.den.policies.mark.__isPolicy;
          outputs =
            map
              (
                result:
                map (marker result) [
                  "igloo"
                  "iceberg"
                ]
              )
              [
                cfg
                kind
                local
                (activate (den: {
                  den.default.includes = [ den.policies.mark ];
                }))
              ];
        };
      expected = {
        name = "mark";
        tagged = true;
        outputs = [
          [
            null
            null
          ]
          [
            "igloo"
            "iceberg"
          ]
          [
            "igloo"
            null
          ]
          [
            "igloo"
            "iceberg"
          ]
        ];
      };
    };

    test-conditional-wrappers = {
      expr = {
        combined = map (marker withWrappers) [
          "igloo"
          "iceberg"
        ];
        predicateFalse = marker (activate (den: {
          den.aspects.igloo.includes = [ (den.lib.policy.when (_: false) den.policies.mark) ];
        })) "igloo";
        otherEntity = marker (activate (den: {
          den.aspects.igloo.includes = [
            (den.lib.policy.for den.hosts.x86_64-linux.iceberg den.policies.mark)
          ];
        })) "igloo";
      };
      expected = {
        combined = [
          "igloo"
          null
        ];
        predicateFalse = null;
        otherEntity = null;
      };
    };

    test-excludes-and-wrapped-identity = {
      expr =
        let
          wrap = den: den.lib.policy.for den.hosts.x86_64-linux.igloo den.policies.mark;
          original = den: { excludes = [ den.policies.mark ]; };
          strict = den: den.lib.policy.strict den.policies.mark;
          when = den: den.lib.policy.when (_: true) den.policies.mark;
        in
        {
          below = map (marker underParent) [
            "igloo"
            "iceberg"
          ];
          wrapped = marker (wrappers wrap (_: {
            excludes = [ ];
          })) "igloo";
          excluded = marker (wrappers wrap (den: {
            excludes = [ den.policies.mark ];
          })) "igloo";
          whenExcluded = marker (wrappers when original) "igloo";
          strictExcluded = marker (wrappers strict original) "igloo";
          changedWrapper = marker (wrappers (den: (strict den) // { name = "changed"; }) original) "igloo";
          timing = map (late: (os (excludesAt late) "igloo").environment.etc ? tools) [
            false
            true
          ];
        };
      expected = {
        below = [
          null
          "iceberg"
        ];
        wrapped = "igloo";
        excluded = null;
        whenExcluded = null;
        strictExcluded = null;
        changedWrapper = "igloo";
        timing = [
          false
          true
        ];
      };
    };

    test-enrichment = {
      expr = {
        readiness = map (enable: (os (enrich enable) "igloo").environment.etc.site-ready.text or null) [
          false
          true
        ];
        policyValue = (os overwrite "igloo").environment.etc.policy-value.text;
        aspectValue = (os overwrite "igloo").environment.etc.aspect-value.text;
      };
      expected = {
        readiness = [
          null
          "igloo"
        ];
        policyValue = "initial";
        aspectValue = "initial";
      };
    };

    test-ten-enrichment-rounds-converge = {
      expr = (os (chain 10) "igloo").networking.hostName;
      expected = "nixos";
    };

    test-self-resolve-distinguishes-inheritance-from-inclusion = {
      expr =
        map
          (
            registerAgain:
            let
              inherit ((os (selfResolve registerAgain) "igloo").environment) etc;
            in
            {
              observed = etc.observed-rack.text or null;
              refired = etc.policy-refired.text or null;
            }
          )
          [
            false
            true
          ];
      expected = [
        {
          observed = "lab";
          refired = null;
        }
        {
          observed = "lab";
          refired = "lab";
        }
      ];
    };

    test-enrichment-cycle = {
      expr = (os (chain 11) "igloo").networking.hostName;
      expectedError = {
        type = "ThrownError";
        msg = "den: enrichment cycle";
      };
    };

    test-per-user-instance-once-each = {
      expr =
        map
          (
            name:
            lib.sort lib.lessThan (builtins.filter (lib.hasPrefix "u-") (os perUser name).boot.kernelModules)
          )
          [
            "igloo"
            "iceberg"
          ];
      expected = [
        [
          "u-pingu"
          "u-tux"
        ]
        [ ]
      ];
    };

    test-one-firing-two-includes = {
      expr =
        let
          inherit ((os pair "igloo").environment) etc;
        in
        [
          etc.first.text
          etc.second.text
        ];
      expected = [
        "yes"
        "yes"
      ];
    };
  };
}
