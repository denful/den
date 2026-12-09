# Backed examples for docs/src/content/docs/explanation/resolving-scopes.mdx.
# Each cell pairs a variant with its control (the same setup with the other
# variant), so every difference the page states is observed here.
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

  # A per-user policy enriches each user scope with its own value; a sibling
  # must not see the other's value.
  siblingSetup =
    mkResolve:
    { den, ... }:
    {
      imports = [ (usersWith mkResolve) ];
      den.policies.note =
        { user, ... }:
        [
          (den.lib.policy.resolve { note = "note-${user.name}"; })
        ];
      den.aspects.describe-note =
        { user, note, ... }:
        {
          user.description = note;
        };
      den.schema.user.includes = [
        den.policies.note
        den.aspects.describe-note
      ];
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
in
{
  flake.tests.docs-resolving-scopes = {
    # Enrichment at the host scope is visible to the user scopes resolved
    # under it.
    test-enrichment-reaches-child-scopes = {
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
              (
                { den, ... }:
                {
                  den.aspects.describe =
                    { user, ... }:
                    {
                      user.description = "user ${user.name}";
                    };
                  den.schema.user.includes = [ den.aspects.describe ];
                }
              )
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

    # Without `.to`, a non-entity binding beside the entity binding enriches
    # the CURRENT scope: one merged value, seen by the host and every user.
    # With `.to`, every binding goes into the new scope only.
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

    # The MicroVM pattern: `.to` a different kind, carrying the existing host.
    # The kind's own includes run with `host` in context. The control resolves
    # `host` again: the host kind's includes do not contain `audit`, so it never
    # runs, until the resolve attaches it with withIncludes.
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
          sameKindWithAudit = run (
            den: host: den.lib.policy.resolve.to.withIncludes "host" [ den.aspects.audit ] { inherit host; }
          );
        };
        expected = {
          otherKind = "audited igloo";
          sameKind = null;
          sameKindWithAudit = "audited igloo";
        };
      };

    # A binding whose name is not an entity kind enriches; no user scope opens.
    test-misnamed-binding-is-enrichment = {
      expr = descriptions (evaluate [
        (usersWith (resolve: user: resolve { member = user; }))
        (
          { den, ... }:
          {
            den.aspects.describe =
              { user, ... }:
              {
                user.description = "user ${user.name}";
              };
            den.schema.user.includes = [ den.aspects.describe ];
          }
        )
      ]);
      expected = {
        pingu = null;
        tux = null;
      };
    };

    # `.to` does not rename a binding: a record bound under another name opens
    # no user entity, and nothing reports it. The control binds `user`.
    test-to-without-its-binding = {
      expr =
        map
          (
            mk:
            descriptions (evaluate [
              (usersWith mk)
              (
                { den, ... }:
                {
                  den.aspects.describe =
                    { user, ... }:
                    {
                      user.description = "user ${user.name}";
                    };
                  den.schema.user.includes = [ den.aspects.describe ];
                }
              )
            ])
          )
          [
            (resolve: user: resolve.to "user" { member = user; })
            (resolve: user: resolve.to "user" { inherit user; })
          ];
      expected = [
        {
          pingu = null;
          tux = null;
        }
        {
          pingu = "user pingu";
          tux = "user tux";
        }
      ];
    };

    # `.shared` and the plain form give the same result, siblings included.
    test-shared-matches-isolated =
      let
        run =
          mk:
          let
            team = evaluate [ (teamSetup mk) ];
            sibling = evaluate [ (siblingSetup mk) ];
          in
          {
            team = {
              users = descriptions team;
              host = etc team "team";
            };
            sibling = descriptions sibling;
          };
      in
      {
        expr = {
          isolated = run (
            resolve: user:
            resolve.to "user" {
              inherit user;
              team = "team-${user.name}";
            }
          );
          shared = run (
            resolve: user:
            resolve.shared.to "user" {
              inherit user;
              team = "team-${user.name}";
            }
          );
          isolatedPlain = run (
            resolve: user:
            resolve {
              inherit user;
              team = "team-${user.name}";
            }
          );
          sharedPlain = run (
            resolve: user:
            resolve.shared {
              inherit user;
              team = "team-${user.name}";
            }
          );
        };
        expected =
          let
            to = {
              team = {
                users = {
                  pingu = "team-pingu";
                  tux = "team-tux";
                };
                host = null;
              };
              sibling = {
                pingu = "note-pingu";
                tux = "note-tux";
              };
            };
            plain = to // {
              team = {
                users = {
                  pingu = "team-tux";
                  tux = "team-tux";
                };
                host = "team-tux";
              };
            };
          in
          {
            isolated = to;
            shared = to;
            isolatedPlain = plain;
            sharedPlain = plain;
          };
      };

    # withIncludes attaches the aspect to that one resolve's scope; an include
    # returned beside the resolves goes to every entity the policy resolves.
    test-withincludes-vs-include-alongside = {
      expr = {
        withIncludes = admins withIncludesOnTux;
        alongside = admins includeAlongside;
        plainWithIncludes = admins (withIncludesForm (resolve: resolve.withIncludes));
        sharedWithIncludes = admins (withIncludesForm (resolve: resolve.shared.withIncludes));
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
        sharedWithIncludes = {
          pingu = false;
          tux = true;
          host = null;
        };
      };
    };

    # An include beside one policy's resolve, when another policy resolves
    # pingu at the same scope. With an explicit target (`.to`) the include
    # stays with its own policy's entities; without one it reaches pingu too.
    test-include-alongside-across-policies =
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
          sharedTo = run (resolve: resolve.shared.to "user");
          plain = run (resolve: resolve);
          shared = run (resolve: resolve.shared);
        };
        expected = {
          to = {
            pingu = false;
            tux = true;
          };
          sharedTo = {
            pingu = false;
            tux = true;
          };
          plain = {
            pingu = true;
            tux = true;
          };
          shared = {
            pingu = true;
            tux = true;
          };
        };
      };

    # withIncludes attaches only when its resolve is the first one for that
    # entity: resolved first without it, tux never gets admin.
    test-withincludes-needs-first-resolve =
      let
        withAdmin =
          den: host:
          den.lib.policy.resolve.to.withIncludes "user" [ den.aspects.admin ] { user = host.users.tux; };
        plainTux = den: host: den.lib.policy.resolve.to "user" { user = host.users.tux; };
        onePolicy = order: admins (den: { host, ... }: map (f: f den host) order);
        # Policies at one scope run in name order, not in `includes` order.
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
      in
      {
        expr = {
          samePolicyPlainFirst = onePolicy [
            plainTux
            withAdmin
          ];
          samePolicyAdminFirst = onePolicy [
            withAdmin
            plainTux
          ];
          twoPoliciesPlainFirst = twoPolicies "b-with-admin" "a-plain-tux";
          twoPoliciesAdminFirst = twoPolicies "a-with-admin" "b-plain-tux";
        };
        expected = {
          samePolicyPlainFirst = {
            pingu = false;
            tux = false;
            host = null;
          };
          samePolicyAdminFirst = {
            pingu = false;
            tux = true;
            host = null;
          };
          twoPoliciesPlainFirst = {
            pingu = false;
            tux = false;
            host = null;
          };
          twoPoliciesAdminFirst = {
            pingu = false;
            tux = true;
            host = null;
          };
        };
      };

    # `.to` with a binding that names nothing (no record) throws, unlike the
    # silent `member = user` case above.
    test-to-with-unnameable-binding-throws = {
      expr =
        map
          (
            mk: !(builtins.tryEval (builtins.deepSeq (descriptions (evaluate [ (usersWith mk) ])) true)).success
          )
          [
            (resolve: _: resolve.to "user" { flag = true; })
            (resolve: user: resolve.to "user" { member = user; })
          ];
      expected = [
        true
        false
      ];
    };

    # withIncludes on enrichment-only or empty bindings: the include goes nowhere.
    test-withincludes-dropped = {
      expr = {
        enrichment = admins withIncludesOnEnrichment;
        empty = admins withIncludesEmpty;
        includeOnly = admins includeOnly;
      };
      expected = {
        enrichment = {
          pingu = false;
          tux = false;
          host = null;
        };
        empty = {
          pingu = false;
          tux = false;
          host = null;
        };
        includeOnly = {
          pingu = false;
          tux = false;
          host = "admin";
        };
      };
    };
  };
}
