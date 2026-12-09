# Backs docs/src/content/docs/extending-den/custom-entity-kinds.mdx. Cells evaluate the
# printed modules on den's real defaults (plain evalModules, no denTest).
{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  try =
    v:
    let
      r = builtins.tryEval (builtins.deepSeq v v);
    in
    if r.success then r.value else "THREW";

  # Step 1 as printed.
  kind =
    { den, lib, ... }:
    {
      den.schema.organization = {
        inherits = [ den.schema.conf ];
        options.label = lib.mkOption { type = lib.types.str; };
      };
    };
  # Step 2 as printed.
  registry =
    { den, lib, ... }:
    {
      options.den.organizations = lib.mkOption {
        type = lib.types.attrsOf (
          den.lib.schema.mkInstanceType {
            strict = den.schema.organization.isStrict;
          } den.schema.organization
        );
        default = { };
      };

      config.den.organizations = {
        acme.label = "Acme";
        globex.label = "Globex";
      };
    };
  # Step 3 as printed.
  resolution =
    {
      den,
      lib,
      config,
      ...
    }:
    {
      den.policies.to-organizations =
        _:
        lib.mapAttrsToList (
          _: organization: den.lib.policy.resolve.to "organization" { inherit organization; }
        ) config.den.organizations;

      den.schema.flake.includes = [ den.policies.to-organizations ];
    };
  # Kind includes and the collector, as printed.
  dns =
    { den, lib, ... }:
    {
      den.aspects.org-dns =
        { organization, ... }:
        {
          dns.records.${organization.name} = organization.label;
        };
      den.schema.organization.includes = [ den.aspects.org-dns ];

      den.policies.collect-dns = _: [
        (den.lib.policy.instantiate {
          name = "dns";
          class = "dns";
          instantiate =
            { modules, ... }:
            (lib.evalModules {
              modules = modules ++ [
                {
                  options.records = lib.mkOption {
                    type = lib.types.attrsOf lib.types.str;
                    default = { };
                  };
                }
              ];
            }).config.records;
          intoAttr = [ "dns" ];
        })
      ];
      den.schema.flake.includes = [ den.policies.collect-dns ];
    };
  # Nesting as printed.
  nesting =
    { den, lib, ... }:
    {
      den.schema.organization.options.sites = lib.mkOption {
        type = lib.types.attrsOf (lib.types.attrsOf lib.types.str);
        default = { };
      };
      den.organizations.acme.sites.hq.name = "hq";

      den.schema.site = {
        isEntity = true;
        parent = "organization";
        includes = [ den.aspects.site-dns ];
      };

      den.policies.organization-to-sites =
        { organization, ... }:
        map (site: den.lib.policy.resolve.to "site" { inherit site; }) (lib.attrValues organization.sites);
      den.schema.organization.includes = [ den.policies.organization-to-sites ];

      den.aspects.site-dns =
        { organization, site, ... }:
        {
          dns.records."${site.name}.${organization.name}" = organization.label;
        };
    };
  # Fan-out as printed.
  fanOut =
    { den, ... }:
    {
      den.aspects.site-count =
        { organization, site, ... }:
        {
          dns.records."count.${site.name}" = organization.name;
        };
      den.schema.organization.includes = [ den.aspects.site-count ];
    };
  plainSubmodule =
    extra:
    evaluate [
      kind
      (
        { den, lib, ... }:
        {
          options.den.organizations = lib.mkOption {
            type = lib.types.attrsOf (lib.types.submodule { imports = [ den.schema.organization ]; });
            default = { };
          };
          config.den.organizations.acme = {
            label = "Acme";
          }
          // extra;
        }
      )
    ];
  # What's changed: a kind names its parent kinds in `inherits`. `parentVia`
  # is the attribute the kind lists den.schema.conf under.
  network =
    parentVia:
    (evaluate [
      { den.schema.conf.options.owner = lib.mkOption { default = "ops"; }; }
      (
        { den, lib, ... }:
        {
          config.den.schema.network = {
            ${parentVia} = [ den.schema.conf ];
            options.cidr = lib.mkOption { type = lib.types.str; };
          };
          options.den.networks = lib.mkOption {
            type = lib.types.attrsOf (den.lib.schema.mkInstanceType { } den.schema.network);
            default = { };
          };
          config.den.networks.lan.cidr = "10.0.0.0/24";
        }
      )
    ]).den.networks.lan;
in
{
  flake.tests.docs-custom-entity-kinds = {
    # `inherits = [ den.schema.conf ]` gives the kind conf's options.
    test-network-inherits-conf = {
      expr = {
        inherit (network "inherits") name cidr owner;
      };
      expected = {
        name = "lan";
        cidr = "10.0.0.0/24";
        owner = "ops";
      };
    };
    # Listing the parent kind in `imports` is refused with an error that says
    # to use `inherits`.
    test-network-imports-conf-refused = {
      expr = (network "imports").owner;
      expectedError = {
        type = "ThrownError";
        msg = "inherits";
      };
    };
    test-kind-and-registry = {
      expr =
        let
          cfg = evaluate [
            kind
            registry
            { den.schema.conf.options.owner = lib.mkOption { default = "ops"; }; }
          ];
          acme = cfg.den.organizations.acme;
        in
        {
          isEntity = cfg.den.schema.organization.isEntity;
          inherit (acme) name label owner;
          resolved = acme ? resolved;
          hasAspect = acme ? hasAspect;
        };
      expected = {
        isEntity = true;
        name = "acme";
        label = "Acme";
        owner = "ops";
        resolved = true;
        hasAspect = true;
      };
    };

    test-strict-registry = {
      expr =
        map
          (
            strict:
            try
              (evaluate [
                kind
                registry
                {
                  den.schema.organization.isStrict = strict;
                  den.organizations.acme.lable = "typo";
                }
              ]).den.organizations.acme.label
          )
          [
            true
            false
          ];
      expected = [
        "THREW"
        "Acme"
      ];
    };

    test-plain-submodule = {
      expr = {
        keys = builtins.attrNames (plainSubmodule { }).den.organizations.acme;
        typo = try (plainSubmodule { lable = "typo"; }).den.organizations.acme.label;
      };
      expected = {
        keys = [
          "aspects"
          "excludes"
          "hasAspect"
          "includes"
          "label"
        ];
        typo = "THREW";
      };
    };

    test-resolution-and-collection = {
      expr =
        (evaluate [
          kind
          registry
          resolution
          dns
        ]).flake.dns;
      expected = {
        acme = "Acme";
        globex = "Globex";
      };
    };

    test-class-keys-need-a-collector = {
      expr =
        (evaluate [
          kind
          registry
          resolution
          {
            den.aspects.org-dns =
              { organization, ... }:
              {
                dns.records.${organization.name} = organization.label;
              };
          }
          (
            { den, ... }:
            {
              den.schema.organization.includes = [ den.aspects.org-dns ];
            }
          )
        ]).flake ? dns;
      expected = false;
    };

    test-nesting = {
      expr =
        (evaluate [
          kind
          registry
          resolution
          dns
          nesting
        ]).flake.dns;
      expected = {
        acme = "Acme";
        globex = "Globex";
        "hq.acme" = "Acme";
      };
    };

    test-nested-scope-sees-parent-without-parent = {
      expr =
        (evaluate [
          kind
          registry
          resolution
          dns
          nesting
          { den.schema.site.parent = lib.mkForce null; }
        ]).flake.dns."hq.acme";
      expected = "Acme";
    };

    test-fan-out-needs-parent = {
      expr =
        map
          (
            withParent:
            (evaluate [
              kind
              registry
              resolution
              dns
              nesting
              fanOut
              { den.schema.site.parent = lib.mkIf (!withParent) (lib.mkForce null); }
            ]).flake.dns."count.hq" or null
          )
          [
            true
            false
          ];
      expected = [
        "acme"
        null
      ];
    };

    test-has-aspect-with-class = {
      expr =
        let
          cfg = evaluate [
            kind
            registry
            resolution
            dns
            (
              { lib, ... }:
              {
                den.schema.organization.options.class = lib.mkOption {
                  type = lib.types.str;
                  default = "dns";
                };
              }
            )
          ];
        in
        cfg.den.organizations.acme.hasAspect cfg.den.aspects.org-dns;
      expected = true;
    };

    test-has-aspect-without-class = {
      expr =
        let
          cfg = evaluate [
            kind
            registry
            resolution
            dns
          ];
        in
        cfg.den.organizations.acme.hasAspect cfg.den.aspects.org-dns;
      expectedError = {
        type = "ThrownError";
        msg = "entity has no .class. or .classes.";
      };
    };

    test-inherits-several-kinds = {
      expr =
        let
          cfg = evaluate [
            (
              { den, lib, ... }:
              {
                config.den.schema.conf.options.owner = lib.mkOption { default = "ops"; };
                config.den.schema.site = {
                  inherits = [ den.schema.conf ];
                  options.code = lib.mkOption { default = "s1"; };
                };
                config.den.schema.campus.inherits = [
                  den.schema.conf
                  den.schema.site
                ];
                options.den.campuses = lib.mkOption {
                  type = lib.types.attrsOf (den.lib.schema.mkInstanceType { } den.schema.campus);
                  default = { };
                };
                config.den.campuses.north = { };
              }
            )
          ];
          north = cfg.den.campuses.north;
        in
        {
          isEntity = cfg.den.schema.campus.isEntity;
          inherit (north) owner code;
        };
      expected = {
        isEntity = true;
        owner = "ops";
        code = "s1";
      };
    };
  };
}
