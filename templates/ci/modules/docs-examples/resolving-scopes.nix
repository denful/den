# Backed examples for docs/src/content/docs/explanation/resolving-scopes.mdx.
# Each cell pairs a variant with its control (the same setup with the other
# variant), so every difference the page states is checked here.
# The folded `networks` example in "Pass a value down" is checked in
# class-modules.nix (test-published-value-*), next to the rule it illustrates.
{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        (
          { den, ... }:
          {
            den.default.nixos.system.stateVersion = "25.11";
            den.migrations.user-host-content.acknowledged = true;
            den.hosts.x86_64-linux.igloo.users = {
              tux = { };
              pingu = { };
            };
            # The examples resolve users themselves.
            den.schema.host.excludes = [ den.policies.host-to-users ];
          }
        )
      ]
      ++ modules;
    }).config;

  igloo = cfg: cfg.flake.nixosConfigurations.igloo.config;
  descriptions =
    cfg: lib.genAttrs [ "pingu" "tux" ] (name: (igloo cfg).users.users.${name}.description or null);
  groups =
    cfg:
    lib.genAttrs [ "pingu" "tux" ] (
      name: builtins.elem "wheel" ((igloo cfg).users.users.${name}.extraGroups or [ ])
    );
  etc = cfg: name: (igloo cfg).environment.etc.${name}.text or null;
  fails = value: !(builtins.tryEval (builtins.deepSeq value true)).success;
  # Which users got the admin aspect, and whether the host's own scope did.
  admins =
    policy:
    let
      cfg = evaluate [ (adminSetup policy) ];
    in
    groups cfg // { host = etc cfg "admin"; };

  # One user scope per host user, built with the given constructor.
  usersWith =
    mkResolve:
    { den, lib, ... }:
    {
      den.policies.my-users =
        { host, ... }: map (user: mkResolve den.lib.policy.resolve user) (lib.attrValues host.users);
      den.aspects.igloo.includes = [ den.policies.my-users ];
    };

  describeWithGreeting =
    { den, ... }:
    {
      den.aspects.describe =
        { user, greeting, ... }:
        {
          user.description = "${greeting}, ${user.name}";
        };
      den.schema.user.includes = [ den.aspects.describe ];
    };

  teamSetup =
    mkResolve:
    { den, ... }:
    {
      imports = [ (usersWith mkResolve) ];
      den.aspects.describe-team =
        { user, team, ... }:
        {
          user.description = team;
        };
      den.schema.user.includes = [ den.aspects.describe-team ];
      den.aspects.host-team =
        { host, team, ... }:
        {
          nixos.environment.etc.team.text = team;
        };
      den.aspects.igloo.includes = [ den.aspects.host-team ];
    };

  adminSetup =
    policy:
    { den, ... }:
    {
      den.aspects.admin = {
        user.extraGroups = [ "wheel" ];
        nixos.environment.etc.admin.text = "admin";
      };
      den.policies.my-users = policy den;
      den.aspects.igloo.includes = [ den.policies.my-users ];
    };

  withIncludesOnTux =
    den:
    { host, ... }:
    [
      (den.lib.policy.resolve.to.withIncludes "user" [ den.aspects.admin ] { user = host.users.tux; })
      (den.lib.policy.resolve.to "user" { user = host.users.pingu; })
    ];

  # The other withIncludes forms, with the kind taken from the binding name.
  withIncludesForm =
    mk: den:
    { host, ... }:
    [
      (mk den.lib.policy.resolve [ den.aspects.admin ] { user = host.users.tux; })
      (den.lib.policy.resolve.to "user" { user = host.users.pingu; })
    ];

  includeAlongside =
    den:
    { host, ... }:
    [
      (den.lib.policy.resolve.to "user" { user = host.users.tux; })
      (den.lib.policy.resolve.to "user" { user = host.users.pingu; })
      (den.lib.policy.include den.aspects.admin)
    ];

  # The include rides a resolve whose bindings name no entity kind.
  withIncludesOnEnrichment =
    den:
    { host, ... }:
    [
      (den.lib.policy.resolve.withIncludes [ den.aspects.admin ] { flag = true; })
    ]
    ++ map (user: den.lib.policy.resolve.to "user" { inherit user; }) (lib.attrValues host.users);

  # Control: an include with no resolve beside it lands in the host's scope.
  includeOnly = den: { host, ... }: [ (den.lib.policy.include den.aspects.admin) ];

  withIncludesEmpty =
    den:
    { host, ... }:
    [
      (den.lib.policy.resolve.to.withIncludes "user" [ den.aspects.admin ] { })
    ]
    ++ map (user: den.lib.policy.resolve.to "user" { inherit user; }) (lib.attrValues host.users);
  # tux resolved twice, once with withIncludes [ admin ] and once without.
  withAdmin =
    den: host:
    den.lib.policy.resolve.to.withIncludes "user" [ den.aspects.admin ] { user = host.users.tux; };
  plainTux = den: host: den.lib.policy.resolve.to "user" { user = host.users.tux; };
  twoPolicies =
    adminName: plainName:
    let
      cfg = evaluate [
        (
          { den, ... }:
          {
            den.aspects.admin = {
              user.extraGroups = [ "wheel" ];
              nixos.environment.etc.admin.text = "admin";
            };
            den.policies.${adminName} = { host, ... }: [ (withAdmin den host) ];
            den.policies.${plainName} = { host, ... }: [ (plainTux den host) ];
            den.aspects.igloo.includes = [
              den.policies.${adminName}
              den.policies.${plainName}
            ];
          }
        )
      ];
    in
    groups cfg // { host = etc cfg "admin"; };

  describeUser =
    { den, ... }:
    {
      den.aspects.describe =
        { user, ... }:
        {
          user.description = "user ${user.name}";
        };
      den.schema.user.includes = [ den.aspects.describe ];
    };
in
{
  flake.tests.docs-resolving-scopes = {
    # A value published at the host scope reaches the user scopes under it.
    test-value-reaches-child-scopes = {
      expr = descriptions (evaluate [
        (usersWith (resolve: user: resolve.to "user" { inherit user; }))
        describeWithGreeting
        (
          { den, ... }:
          {
            den.policies.greet =
              { host, ... }:
              [
                (den.lib.policy.resolve { greeting = "hello from ${host.name}"; })
              ];
            den.aspects.igloo.includes = [ den.policies.greet ];
          }
        )
      ]);
      expected = {
        pingu = "hello from igloo, pingu";
        tux = "hello from igloo, tux";
      };
    };

    # A binding named after an entity kind resolves that entity; `.to` names
    # the kind explicitly. Same result.
    test-plain-and-to-resolve-the-entity = {
      expr =
        map
          (
            mk:
            descriptions (evaluate [
              (usersWith mk)
              describeUser
            ])
          )
          [
            (resolve: user: resolve { inherit user; })
            (resolve: user: resolve.to "user" { inherit user; })
          ];
      expected = lib.replicate 2 {
        pingu = "user pingu";
        tux = "user tux";
      };
    };

    # Without `.to`, a non-entity binding beside the entity binding goes to
    # the current scope: one value, seen by the host and every user. With
    # `.to`, every binding goes into the new scope only.
    test-extra-binding-plain-vs-to =
      let
        run =
          mk:
          let
            cfg = evaluate [ (teamSetup mk) ];
          in
          {
            users = descriptions cfg;
            host = etc cfg "team";
          };
      in
      {
        expr = {
          plain = run (
            resolve: user:
            resolve {
              inherit user;
              team = "team-${user.name}";
            }
          );
          to = run (
            resolve: user:
            resolve.to "user" {
              inherit user;
              team = "team-${user.name}";
            }
          );
        };
        expected = {
          plain = {
            users = {
              pingu = "team-tux";
              tux = "team-tux";
            };
            host = "team-tux";
          };
          to = {
            users = {
              pingu = "team-pingu";
              tux = "team-tux";
            };
            host = null;
          };
        };
      };

    # `.to` with the record bound under another name, or with no record, is
    # an error. The control binds it under the kind's name.
    test-to-needs-the-kind-binding = {
      expr = map (mk: fails (descriptions (evaluate [ (usersWith mk) ]))) [
        (resolve: user: resolve.to "user" { member = user; })
        (resolve: _: resolve.to "user" { flag = true; })
        (resolve: user: resolve.to "user" { inherit user; })
      ];
      expected = [
        true
        true
        false
      ];
    };

    # The MicroVM pattern: `.to` a different kind, carrying the existing host.
    # The kind's own includes run with `host` in context. Resolving `host`
    # again does not run them, unless the resolve attaches them itself;
    # withIncludes on a routing kind with only `host` bound attaches too.
    test-to-another-kind-with-same-entity =
      let
        run =
          mk:
          etc (evaluate [
            (
              { den, ... }:
              {
                den.aspects.audit =
                  { host, ... }:
                  {
                    nixos.environment.etc.audit.text = "audited ${host.name}";
                  };
                den.schema.audit-host.includes = [ den.aspects.audit ];
                # A routing kind with no includes of its own.
                den.schema.audit-target.includes = [ ];
                den.policies.to-audit = { host, ... }: [ (mk den host) ];
                den.aspects.igloo.includes = [ den.policies.to-audit ];
              }
            )
          ]) "audit";
      in
      {
        expr = {
          otherKind = run (den: host: den.lib.policy.resolve.to "audit-host" { inherit host; });
          sameKind = run (den: host: den.lib.policy.resolve.to "host" { inherit host; });
          routingWithIncludes = run (
            den: host:
            den.lib.policy.resolve.to.withIncludes "audit-target" [ den.aspects.audit ] { inherit host; }
          );
          sameKindWithAudit = run (
            den: host: den.lib.policy.resolve.to.withIncludes "host" [ den.aspects.audit ] { inherit host; }
          );
        };
        expected = {
          otherKind = "audited igloo";
          sameKind = null;
          sameKindWithAudit = "audited igloo";
          routingWithIncludes = "audited igloo";
        };
      };

    # withIncludes attaches the aspect to that one resolve's entity; an
    # include returned beside the resolves goes to every entity the policy
    # resolves. Neither reaches the host.
    test-withincludes-vs-include-alongside = {
      expr = {
        withIncludes = admins withIncludesOnTux;
        alongside = admins includeAlongside;
        plainWithIncludes = admins (withIncludesForm (resolve: resolve.withIncludes));
        includeOnly = admins includeOnly;
      };
      expected = {
        withIncludes = {
          pingu = false;
          tux = true;
          host = null;
        };
        alongside = {
          pingu = true;
          tux = true;
          host = null;
        };
        plainWithIncludes = {
          pingu = false;
          tux = true;
          host = null;
        };
        includeOnly = {
          pingu = false;
          tux = false;
          host = "admin";
        };
      };
    };

    # An include beside one policy's resolve stays with that policy's
    # entities, with or without `.to`: pingu, resolved by another policy at
    # the same scope, never gets it.
    test-include-alongside-stays-with-its-policy =
      let
        run =
          mk:
          groups (evaluate [
            (
              { den, ... }:
              {
                den.aspects.admin.user.extraGroups = [ "wheel" ];
                den.policies.tux-admin =
                  { host, ... }:
                  [
                    (mk den.lib.policy.resolve { user = host.users.tux; })
                    (den.lib.policy.include den.aspects.admin)
                  ];
                den.policies.pingu =
                  { host, ... }:
                  [
                    (den.lib.policy.resolve.to "user" { user = host.users.pingu; })
                  ];
                den.aspects.igloo.includes = [
                  den.policies.tux-admin
                  den.policies.pingu
                ];
              }
            )
          ]);
      in
      {
        expr = {
          to = run (resolve: resolve.to "user");
          plain = run (resolve: resolve);
        };
        expected = lib.genAttrs [ "to" "plain" ] (_: {
          pingu = false;
          tux = true;
        });
      };

    # withIncludes applies however many times the entity is resolved, in any
    # order, within one policy or across two (whatever their names).
    test-withincludes-any-order = {
      expr = {
        samePolicyPlainFirst = admins (
          den:
          { host, ... }:
          [
            (plainTux den host)
            (withAdmin den host)
          ]
        );
        samePolicyAdminFirst = admins (
          den:
          { host, ... }:
          [
            (withAdmin den host)
            (plainTux den host)
          ]
        );
        twoPoliciesPlainFirst = twoPolicies "b-with-admin" "a-plain-tux";
        twoPoliciesAdminFirst = twoPolicies "a-with-admin" "b-plain-tux";
      };
      expected =
        lib.genAttrs
          [
            "samePolicyPlainFirst"
            "samePolicyAdminFirst"
            "twoPoliciesPlainFirst"
            "twoPoliciesAdminFirst"
          ]
          (_: {
            pingu = false;
            tux = true;
            host = null;
          });
    };

    # withIncludes on a resolve that names no entity (enrichment-only or empty
    # bindings) is an error. The control resolves tux.
    test-withincludes-needs-an-entity = {
      expr = map (policy: fails (admins policy)) [
        withIncludesOnEnrichment
        withIncludesEmpty
        withIncludesOnTux
      ];
      expected = [
        true
        true
        false
      ];
    };

    # The folded plain-form example: resolve.withIncludes on tux and plain
    # resolve on pingu, both bound under `user`, match the `.to` forms.
    test-plain-withincludes-fold = {
      expr = admins (
        den:
        { host, ... }:
        [
          (den.lib.policy.resolve.withIncludes [ den.aspects.admin ] { user = host.users.tux; })
          (den.lib.policy.resolve { user = host.users.pingu; })
        ]
      );
      expected = {
        pingu = false;
        tux = true;
        host = null;
      };
    };
  };
}
