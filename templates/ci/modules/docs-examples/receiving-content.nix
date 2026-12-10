# Backs docs/src/content/docs/explanation/receiving-content.mdx: each snippet as printed.
{ denTest, lib, ... }:
let
  # The page's printed shared setup. denTest turns den's transition defaults off;
  # forcing them back on makes each cell evaluate as a reader's config does.
  shared = {
    den.internal.transitionDefaults = lib.mkForce true;
    den.migrations.user-host-content.acknowledged = lib.mkDefault true;
    den.schema.user.classes = [
      "user"
      "homeManager"
    ];
  };
  rcTest =
    f:
    denTest (
      lib.setFunctionArgs (
        args:
        let
          r = f args;
        in
        r // { imports = (r.imports or [ ]) ++ [ shared ]; }
      ) (lib.functionArgs f)
    );
  twoUsers = {
    den.hosts.x86_64-linux.igloo.users = {
      tux = { };
      pingu = { };
    };
  };
  # The page's running example: tux places a file on its host with include.at.
  toHost =
    { den, ... }:
    {
      den.aspects.tux.policies.to-host =
        { host, user, ... }:
        [ (den.lib.policy.include.at host { nixos.environment.etc.at.text = user.name; }) ];
      den.aspects.tux.includes = [ den.aspects.tux.policies.to-host ];
    };
  # A second user's delivery to the host, used as the allowed policy.
  trusted =
    { den, ... }:
    {
      den.policies.trusted =
        { host, user, ... }:
        [
          (den.lib.policy.provide {
            class = "nixos";
            receiver = host;
            module.environment.etc."trusted-${user.name}".text = "x";
          })
        ];
      den.aspects.pingu.includes = [ den.policies.trusted ];
    };
  etcHas = igloo: k: igloo.environment.etc ? ${k};
  hmVar = igloo: v: igloo.home-manager.users.tux.home.sessionVariables.${v} or "<missing>";
  hostPolicy =
    { den, ... }:
    {
      den.policies.hp =
        { host, user, ... }: [ (den.lib.policy.include { homeManager.home.sessionVariables.HP = "x"; }) ];
      den.aspects.igloo.includes = [ den.policies.hp ];
    };
  strictHp =
    { den, ... }:
    {
      den.policies.hp = den.lib.policy.strict (
        { host, user, ... }: [ (den.lib.policy.include { homeManager.home.sessionVariables.HP = "x"; }) ]
      );
      den.aspects.igloo.includes = [ den.policies.hp ];
    };
  mkThing =
    den: x:
    den.lib.policy.mkPolicy "thing(${x})" (
      { host, user, ... }:
      [
        (den.lib.policy.provide {
          class = "nixos";
          receiver = host;
          module.environment.etc."thing-${x}".text = "x";
        })
      ]
    );
in
{
  flake.tests.docs-receiving-content = {
    test-include-at-host = rcTest (
      { den, igloo, ... }:
      {
        imports = [
          twoUsers
          toHost
        ];
        expr = igloo.environment.etc.at.text;
        expected = "tux";
      }
    );

    test-include-at-user = rcTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.policies.to-user =
          { host, user, ... }:
          [ (den.lib.policy.include.at user { homeManager.home.sessionVariables.AT = host.name; }) ];
        den.aspects.igloo.includes = [ den.policies.to-user ];
        expr = hmVar igloo "AT";
        expected = "igloo";
      }
    );

    test-include-at-non-relatum = rcTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg = { };
        den.policies.cross =
          { host, user, ... }:
          [
            (den.lib.policy.include.at den.hosts.x86_64-linux.iceberg { nixos.environment.etc.x.text = "x"; })
          ];
        den.aspects.igloo.includes = [ den.policies.cross ];
        expr = etcHas igloo "x";
        expectedError = {
          type = "ThrownError";
          msg = "include.at names iceberg, which is not one of this policy instance's relata";
        };
      }
    );

    # The admits example as printed: trusted lands, to-host is withheld, accounts land.
    test-admits-example = rcTest (
      { den, igloo, ... }:
      {
        imports = [
          twoUsers
          toHost
          trusted
        ];
        den.aspects.tux.user.description = "tux";
        den.aspects.igloo.admits = {
          default = "deny";
          allow = [ den.policies.trusted ];
          deny = [ den.aspects.tux.policies.to-host ];
        };
        expr = {
          trusted = etcHas igloo "trusted-pingu";
          at = etcHas igloo "at";
          account = igloo.users.users.tux.description;
        };
        expected = {
          trusted = true;
          at = false;
          account = "tux";
        };
      }
    );

    test-admits-null-default-allows = rcTest (
      { den, igloo, ... }:
      {
        imports = [
          twoUsers
          trusted
        ];
        expr = {
          default = den.aspects.igloo.admits.default;
          lands = etcHas igloo "trusted-pingu";
        };
        expected = {
          default = null;
          lands = true;
        };
      }
    );

    test-admits-default-deny-refuses-unlisted = rcTest (
      { den, igloo, ... }:
      {
        imports = [
          twoUsers
          trusted
        ];
        den.aspects.igloo.admits.default = "deny";
        expr = etcHas igloo "trusted-pingu";
        expectedError = {
          type = "ThrownError";
          msg = "delivery of `[^`]*trusted` from pingu denied on igloo";
        };
      }
    );

    test-admits-deny-beats-allow = rcTest (
      { den, igloo, ... }:
      {
        imports = [
          twoUsers
          trusted
        ];
        den.aspects.igloo.admits = {
          allow = [ den.policies.trusted ];
          deny = [ den.policies.trusted ];
        };
        expr = etcHas igloo "trusted-pingu";
        expected = false;
      }
    );

    test-admits-layer-cannot-loosen = rcTest (
      { den, igloo, ... }:
      {
        imports = [
          twoUsers
          trusted
        ];
        den.schema.host.admits.default = "deny";
        den.aspects.igloo.admits.default = "allow";
        expr = etcHas igloo "trusted-pingu";
        expectedError = {
          type = "ThrownError";
          msg = "denied on igloo";
        };
      }
    );

    # A user-kind admits governs deliveries to users, a host-kind one to hosts.
    test-admits-receiver-kind = rcTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.policies.to-user =
          { host, user, ... }:
          [
            (den.lib.policy.provide {
              class = "homeManager";
              receiver = user;
              module.home.sessionVariables.AT = host.name;
            })
          ];
        den.aspects.igloo.includes = [ den.policies.to-user ];
        den.schema.host.admits.deny = [ den.policies.to-user ];
        expr = hmVar igloo "AT";
        expected = "igloo";
      }
    );

    test-admits-receiver-kind-user-deny = rcTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.policies.to-user =
          { host, user, ... }:
          [
            (den.lib.policy.provide {
              class = "homeManager";
              receiver = user;
              module.home.sessionVariables.AT = host.name;
            })
          ];
        den.aspects.igloo.includes = [ den.policies.to-user ];
        den.schema.user.admits.deny = [ den.policies.to-user ];
        expr = hmVar igloo "AT";
        expected = "<missing>";
      }
    );

    # At the entity the policy fires at, include.at is a plain include: admits does not see it.
    test-include-at-firing-entity-not-admitted = rcTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.policies.to-user =
          { host, user, ... }:
          [ (den.lib.policy.include.at user { homeManager.home.sessionVariables.AT = host.name; }) ];
        den.aspects.igloo.includes = [ den.policies.to-user ];
        den.schema.user.admits.deny = [ den.policies.to-user ];
        expr = hmVar igloo "AT";
        expected = "igloo";
      }
    );

    test-admits-match-by-value-allowed = rcTest (
      { den, igloo, ... }:
      let
        deliver =
          file:
          den.lib.policy.mkPolicy "deliver" (
            { host, user, ... }:
            [
              (den.lib.policy.provide {
                class = "nixos";
                receiver = host;
                module.environment.etc.${file}.text = "x";
              })
            ]
          );
        allowedOne = deliver "allowed";
      in
      {
        imports = [ twoUsers ];
        den.aspects.tux.includes = [ allowedOne ];
        den.aspects.igloo.admits = {
          default = "deny";
          allow = [ allowedOne ];
        };
        expr = etcHas igloo "allowed";
        expected = true;
      }
    );

    test-admits-match-by-value-other-refused = rcTest (
      { den, igloo, ... }:
      let
        deliver =
          file:
          den.lib.policy.mkPolicy "deliver" (
            { host, user, ... }:
            [
              (den.lib.policy.provide {
                class = "nixos";
                receiver = host;
                module.environment.etc.${file}.text = "x";
              })
            ]
          );
        allowedOne = deliver "allowed";
      in
      {
        imports = [ twoUsers ];
        den.aspects.tux.includes = [ allowedOne ];
        den.aspects.pingu.includes = [ (deliver "other") ];
        den.aspects.igloo.admits = {
          default = "deny";
          allow = [ allowedOne ];
        };
        expr = etcHas igloo "other";
        expectedError = {
          type = "ThrownError";
          msg = "denied on igloo";
        };
      }
    );

    test-channels-land-under-default-deny = rcTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.tux.user.description = "tux";
        den.aspects.tux.homeManager.home.sessionVariables.HM = "x";
        den.aspects.igloo.admits.default = "deny";
        expr = {
          account = igloo.users.users.tux.description;
          hm = hmVar igloo "HM";
        };
        expected = {
          account = "tux";
          hm = "x";
        };
      }
    );

    test-channel-withheld-by-deny-entry = rcTest (
      { den, igloo, ... }:
      {
        imports = [ twoUsers ];
        den.aspects.tux.user.description = "tux";
        den.aspects.igloo.admits.deny = [ den.policies.user-to-host ];
        expr = igloo.users.users.tux.description or "<absent>";
        expected = "<absent>";
      }
    );

    test-user-aspects-allowed = rcTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.tux.nixos.environment.etc.ua.text = "x";
        den.aspects.igloo.includes = [ den.batteries.user-aspects ];
        den.aspects.igloo.admits = {
          default = "deny";
          allow = [ den.batteries.user-aspects ];
        };
        expr = etcHas igloo "ua";
        expected = true;
      }
    );

    test-user-aspects-not-allowed = rcTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.tux.nixos.environment.etc.ua.text = "x";
        den.aspects.igloo.includes = [ den.batteries.user-aspects ];
        den.aspects.igloo.admits.default = "deny";
        expr = etcHas igloo "ua";
        expectedError = {
          type = "ThrownError";
          msg = "igloo includes den.batteries.user-aspects but admits.default = \"deny\" and it is not in admits.allow";
        };
      }
    );

    test-user-aspects-transition-default = rcTest (
      { den, igloo, ... }:
      {
        den.migrations.user-host-content.acknowledged = false;
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.tux.nixos.environment.etc.ua.text = "x";
        den.aspects.igloo.admits.default = "deny";
        expr = etcHas igloo "ua";
        expectedError = {
          type = "ThrownError";
          msg = "igloo receives users' content through the transition default \\(den.batteries.user-aspects\\) but admits.default = \"deny\"";
        };
      }
    );

    test-enforcement-default-relatum-excludes = rcTest (
      { den, igloo, ... }:
      {
        imports = [ hostPolicy ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.tux.excludes = [ den.policies.hp ];
        expr = hmVar igloo "HP";
        expected = "<missing>";
      }
    );

    test-enforcement-strict-policy-example = rcTest (
      { den, igloo, ... }:
      {
        imports = [ strictHp ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.tux.excludes = [ den.policies.hp ];
        expr = hmVar igloo "HP";
        expected = "x";
      }
    );

    test-enforcement-registrant-excludes-strict = rcTest (
      { den, igloo, ... }:
      {
        imports = [ strictHp ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.excludes = [ den.policies.hp ];
        expr = hmVar igloo "HP";
        expected = "<missing>";
      }
    );

    test-enforcement-lenient-overrides-strict = rcTest (
      { den, igloo, ... }:
      {
        imports = [ strictHp ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.policyEnforcement = "lenient";
        den.aspects.tux.excludes = [ den.policies.hp ];
        expr = hmVar igloo "HP";
        expected = "<missing>";
      }
    );

    test-enforcement-schema-strict-wins = rcTest (
      { den, igloo, ... }:
      {
        imports = [ hostPolicy ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.host.policyEnforcement = "strict";
        den.aspects.igloo.policyEnforcement = "lenient";
        den.aspects.tux.excludes = [ den.policies.hp ];
        expr = hmVar igloo "HP";
        expected = "x";
      }
    );

    test-enforcement-two-sided-strict-no-effect = rcTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.policies.both = den.lib.policy.strict (
          { host, user, ... }: [ (den.lib.policy.include { homeManager.home.sessionVariables.BOTH = "x"; }) ]
        );
        den.default.includes = [ den.policies.both ];
        den.aspects.tux.excludes = [ den.policies.both ];
        expr = hmVar igloo "BOTH";
        expected = "<missing>";
      }
    );

    test-exclude-aspect-reaches-its-policies = rcTest (
      { den, igloo, ... }:
      {
        imports = [ twoUsers ];
        den.policies.tools-to-host =
          { host, user, ... }:
          [
            (den.lib.policy.provide {
              class = "nixos";
              receiver = host;
              module.environment.etc."tools-${user.name}".text = "x";
            })
          ];
        den.aspects.tools.includes = [ den.policies.tools-to-host ];
        den.aspects.tux.includes = [ den.aspects.tools ];
        den.aspects.igloo.excludes = [ den.aspects.tools ];
        expr = etcHas igloo "tools-tux";
        expected = false;
      }
    );

    test-exclude-path-boundary = rcTest (
      { den, igloo, ... }:
      {
        imports = [ twoUsers ];
        den.policies.toolsx-to-host =
          { host, user, ... }:
          [
            (den.lib.policy.provide {
              class = "nixos";
              receiver = host;
              module.environment.etc."toolsx-${user.name}".text = "x";
            })
          ];
        den.aspects.toolsx.includes = [ den.policies.toolsx-to-host ];
        den.aspects.tools.nixos.environment.etc.tools.text = "x";
        den.aspects.tux.includes = [
          den.aspects.tools
          den.aspects.toolsx
        ];
        den.aspects.igloo.excludes = [ den.aspects.tools ];
        expr = {
          tools = etcHas igloo "tools";
          toolsx = etcHas igloo "toolsx-tux";
        };
        expected = {
          tools = false;
          toolsx = true;
        };
      }
    );

    # The wrapper example as printed.
    test-exclude-reaches-wrapper = rcTest (
      { den, igloo, ... }:
      {
        imports = [ twoUsers ];
        den.policies.w =
          { host, user, ... }:
          [
            (den.lib.policy.provide {
              class = "nixos";
              receiver = host;
              module.environment.etc.w.text = "x";
            })
          ];
        den.policies.sw = den.lib.policy.strict den.policies.w;
        den.aspects.tux.includes = [ den.policies.sw ];
        den.aspects.tux.excludes = [ den.policies.w ];
        expr = etcHas igloo "w";
        expected = false;
      }
    );

    test-exclude-modified-wrapper-not-reached = rcTest (
      { den, igloo, ... }:
      {
        imports = [ twoUsers ];
        den.policies.w =
          { host, user, ... }:
          [
            (den.lib.policy.provide {
              class = "nixos";
              receiver = host;
              module.environment.etc.w.text = "x";
            })
          ];
        den.aspects.tux.includes = [ ((den.lib.policy.strict den.policies.w) // { name = "x"; }) ];
        den.aspects.tux.excludes = [ den.policies.w ];
        expr = etcHas igloo "w";
        expected = true;
      }
    );

    test-exclude-constructor-call-removes-nothing = rcTest (
      { den, igloo, ... }:
      {
        imports = [ twoUsers ];
        den.aspects.tux.includes = [ (mkThing den "a") ];
        den.aspects.igloo.excludes = [ (mkThing den "a") ];
        expr = etcHas igloo "thing-a";
        expected = true;
      }
    );

    test-exclude-bound-record-removes = rcTest (
      { den, igloo, ... }:
      let
        a = mkThing den "a";
      in
      {
        imports = [ twoUsers ];
        den.aspects.tux.includes = [ a ];
        den.aspects.igloo.excludes = [ a ];
        expr = etcHas igloo "thing-a";
        expected = false;
      }
    );

    test-exclude-constructor-warning = rcTest (
      { den, ... }:
      let
        fxLib = den.lib.aspects.fx;
        hostRoot = den.lib.resolveEntity "host" { host = den.hosts.x86_64-linux.igloo; };
        state =
          (fxLib.pipeline.fxFullResolve {
            class = "nixos";
            ctx = fxLib.aspect.ctxFromHandlers (hostRoot.__scopeHandlers or { });
            self = den.lib.aspects.normalizeRoot hostRoot;
          }).state;
      in
      {
        imports = [ twoUsers ];
        den.aspects.tux.includes = [ (mkThing den "a") ];
        den.aspects.igloo.excludes = [ (mkThing den "a") ];
        expr = fxLib.handlers.unmatchedRawRefExcludes state;
        expected = [
          "den: exclude in aspect 'igloo' names policy 'thing(a)', which never registered in this resolution — the exclude suppresses nothing; a policy named `thing(a)` did register: if it is built by a constructor, bind it once and use that value in both places, or register it under `den.policies`"
        ];
      }
    );

    # At the firing entity include.atClass is a plain include too: the class is not overridden.
    test-include-at-class-at-firing-entity = rcTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.policies.local =
          { host, ... }:
          [
            (den.lib.policy.include.atClass "darwin" host {
              nixos.environment.etc.local-nixos.text = "x";
            })
          ];
        den.aspects.igloo.includes = [ den.policies.local ];
        expr = igloo.environment.etc ? local-nixos;
        expected = true;
      }
    );

    # A constructor that returns the same function value matches its own call.
    test-exclude-same-function-value-matches = rcTest (
      { den, igloo, ... }:
      let
        fn =
          { host, user, ... }:
          [
            (den.lib.policy.provide {
              class = "nixos";
              receiver = host;
              module.environment.etc.same.text = "x";
            })
          ];
        mkSame = _: den.lib.policy.mkPolicy "same" fn;
      in
      {
        imports = [ twoUsers ];
        den.aspects.tux.includes = [ (mkSame "a") ];
        den.aspects.igloo.excludes = [ (mkSame "a") ];
        expr = etcHas igloo "same";
        expected = false;
      }
    );
  };
}
