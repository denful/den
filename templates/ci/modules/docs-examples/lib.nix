# The examples in docs/src/content/docs/reference/lib.mdx.
{
  denTest,
  inputs,
  lib,
  ...
}:
let
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;

  # The page's den.lib.cond example, on two hosts that differ in `environment`.
  condFleet = {
    den.hosts.x86_64-linux.web = {
      environment = "prod";
    };
    den.hosts.x86_64-linux.lab = {
      environment = "dev";
    };
  };
  hostsWithUser =
    den: n:
    builtins.filter (h: den.hosts.x86_64-linux.${h}.users ? ${n}) [
      "web"
      "lab"
    ];
in
{
  flake.tests.docs-lib = {
    # Every export the page names exists under den.lib.
    test-documented-exports-exist = denTest (
      { den, ... }:
      {
        expr = builtins.filter (p: !lib.hasAttrByPath p den.lib) (
          map (lib.splitString ".") [
            "__findFile"
            "aspects.resolve"
            "aspects.resolveImports"
            "aspects.resolveWithPaths"
            "aspects.resolveWithState"
            "aspects.hasAspectIn"
            "aspects.collectPathSet"
            "aspects.mkEntityHasAspect"
            "aspects.mkProjectedHasAspect"
            "resolveEntity"
            "home-env.makeHomeEnv"
            "home-env.mkDetectHost"
            "home-env.mkIntoClassUsers"
            "policy.resolve"
            "policy.include"
            "policy.exclude"
            "policy.deliver"
            "policy.route"
            "policy.provide"
            "policy.instantiate"
            "policy.spawn"
            "policy.pipelineOnly"
            "policy.pipe"
            "policy.mkPolicy"
            "policy.for"
            "policy.when"
            "policy.strict"
            "policyInspect.inspect"
            "cond.eq"
            "cond.all"
            "cond.any"
            "cond.not"
            "cond.always"
            "cond.predicate"
            "nh.denPackages"
            "nh.denShell"
            "nh.denApps"
            "nh.hostApps"
            "nh.homeApps"
            "strict"
            "schema.mkInstanceType"
            "schema.mkSchemaOption"
            "schema.mkStrictModule"
            "fx.send"
            "fx.handle"
            "capture"
            "forward.forwardEach"
            "forward.forwardItem"
            "cond.isCondition"
            "cond.isRefusal"
            "cond.isPredicate"
            "cond.paths"
            "cond.decide"
            "schema.mkInstanceRegistry"
            "acceptance.mutualProviderKey"
            "acceptance.mutualProviderDefaultKey"
            "acceptance.userAspectsKey"
            "acceptance.userAspectsDefaultKey"
            "acceptance.isAcceptanceKey"
            "acceptance.acceptedUsers"
            "acceptance.acceptsExplicitly"
            "acceptance.accepts"
            "acceptance.atCtx"
            "argsName.setOf"
            "argsName.pathOf"
            "argsName.withoutStoreHash"
            "enforcement.strictest"
            "migrations.removalDate"
            "migrations.transitionActive"
            "nixModule"
            "nsTypes.namespaceType"
            "schemaUtil.schemaEntityKinds"
            "schemaUtil.schemaEntityKindsSet"
            "schemaUtil.schemaArgKinds"
            "synthesizePolicies.resolveArgsSatisfied"
          ]
        );
        expected = [ ];
      }
    );

    test-resolve-entity-record = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        expr =
          let
            r = den.lib.resolveEntity "host" { host = den.hosts.x86_64-linux.igloo; };
          in
          {
            keys = builtins.attrNames r;
            kind = r.__entityKind;
          };
        expected = {
          keys = [
            "__entityKind"
            "__scopeHandlers"
            "excludes"
            "includes"
            "meta"
            "name"
          ];
          kind = "host";
        };
      }
    );

    test-resolve-flake-example = denTest (
      { den, ... }:
      {
        expr =
          builtins.isList
            (den.lib.aspects.resolve "flake" (den.lib.resolveEntity "flake" { })).imports;
        expected = true;
      }
    );

    test-cond-example = denTest (
      { den, ... }:
      {
        imports = [ condFleet ];
        den.users.alice = {
          team = "ops";
          hosts = [
            (den.lib.cond.all [
              (den.lib.cond.eq [ "host" "environment" ] "prod")
              (den.lib.cond.eq [ "user" "team" ] "ops")
            ])
          ];
        };
        expr = hostsWithUser den "alice";
        expected = [ "web" ];
      }
    );

    test-cond-unknown-path = denTest (
      { den, ... }:
      {
        imports = [ condFleet ];
        den.users.alice.hosts = [ (den.lib.cond.eq [ "host" "rack" ] "a1") ];
        expr = hostsWithUser den "alice";
        expectedError = {
          type = "ThrownError";
          msg = "neither a declared option nor a defined field";
        };
      }
    );

    test-cond-predicate-in-all = denTest (
      { den, ... }:
      {
        imports = [ condFleet ];
        den.predicates.always-true = _: true;
        den.users.alice.hosts = [ (den.lib.cond.all [ (den.lib.cond.predicate "always-true") ]) ];
        expr = hostsWithUser den "alice";
        expectedError = {
          type = "ThrownError";
          msg = "a condition den can.t decide";
        };
      }
    );

    test-strict-value = denTest (
      { den, ... }:
      {
        expr = den.lib.strict;
        expected = {
          isStrict = true;
        };
      }
    );

    test-strict-host-refuses = denTest (
      { den, ... }:
      {
        den.schema.host = den.lib.strict;
        den.hosts.x86_64-linux.igloo.arbitrary = 1;
        expr = den.hosts.x86_64-linux.igloo.hostName;
        expectedError = {
          type = "ThrownError";
          msg = "is not declared on host";
        };
      }
    );

    test-nh = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.homes.x86_64-linux.tux = { };
        expr = {
          packages = builtins.attrNames (den.lib.nh.denPackages { } pkgs);
          apps = map builtins.length [
            (den.lib.nh.denApps { } pkgs)
            (den.lib.nh.hostApps { } pkgs)
            (den.lib.nh.homeApps { } pkgs)
          ];
        };
        expected = {
          packages = [
            "igloo"
            "tux"
          ];
          apps = [
            2
            1
            1
          ];
        };
      }
    );

    test-fx = denTest (
      { den, ... }:
      {
        expr =
          (den.lib.fx.handle {
            handlers.host =
              { param, state }:
              {
                resume = "igloo";
                inherit state;
              };
            state = { };
          } (den.lib.fx.send "host" false)).value;
        expected = "igloo";
      }
    );

    test-policy-inspect = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        expr = builtins.hasAttr "host-to-users" (
          den.lib.policyInspect.inspect {
            kind = "host";
            context.host = den.hosts.x86_64-linux.igloo;
          }
        );
        expected = true;
      }
    );

    test-instance-type = denTest (
      { den, ... }:
      {
        expr =
          let
            registryUserType = den.lib.schema.mkInstanceType {
              strict = den.schema.user.isStrict;
              extraModules = [
                (
                  { lib, name, ... }:
                  {
                    options.userName = lib.mkOption {
                      type = lib.types.str;
                      default = name;
                    };
                  }
                )
              ];
            } den.schema.user;
          in
          (lib.evalModules {
            modules = [
              {
                options.reg = lib.mkOption { type = lib.types.attrsOf registryUserType; };
                config.reg.alice = { };
              }
            ];
          }).config.reg.alice.userName;
        expected = "alice";
      }
    );

    # Without `strict`, a den kind's instance type is closed even when isStrict is false.
    test-instance-type-closed-by-default = denTest (
      { den, ... }:
      {
        expectedError = {
          type = "ThrownError";
          msg = "\"freeTag\" (is|are) not declared on user";
        };
        expr =
          (lib.evalModules {
            modules = [
              {
                options.reg = lib.mkOption {
                  type = lib.types.attrsOf (den.lib.schema.mkInstanceType { } den.schema.user);
                };
                config.reg.alice.freeTag = 1;
              }
            ];
          }).config.reg.alice.freeTag;
      }
    );

    test-instance-type-open = denTest (
      { den, ... }:
      {
        den.schema.user.isStrict = true;
        expr =
          (lib.evalModules {
            modules = [
              {
                options.reg = lib.mkOption {
                  type = lib.types.attrsOf (den.lib.schema.mkInstanceType { strict = false; } den.schema.user);
                };
                config.reg.alice.freeTag = 1;
              }
            ];
          }).config.reg.alice.freeTag;
        expected = 1;
      }
    );

    test-find-file = denTest (
      { den, ... }:
      {
        den.aspects.igloo.nixos = { };
        expr = {
          battery = (den.lib.__findFile [ ] "den/define-user").name;
          aspect = (den.lib.__findFile [ ] "den.aspects.igloo").name;
        };
        expected = {
          battery = "define-user";
          aspect = "igloo";
        };
      }
    );

    test-resolve-records = denTest (
      { den, ... }:
      {
        expr =
          let
            root = den.lib.resolveEntity "flake" { };
            s = (den.lib.aspects.resolveWithState "flake" root).state;
          in
          {
            withPaths = builtins.attrNames (den.lib.aspects.resolveWithPaths "flake" root);
            stateHasPaths = s ? pathSetByScope;
            stateHasEntries = s ? entries || s ? ctxTrace;
          };
        expected = {
          withPaths = [
            "edgeTrace"
            "fleet"
            "imports"
            "pathSetByScope"
            "scopeContexts"
            "scopeEntityKind"
          ];
          stateHasPaths = true;
          stateHasEntries = false;
        };
      }
    );

    test-strict-aspect-per-key = denTest (
      { den, ... }:
      {
        den.schema.aspect = den.lib.strict;
        den.aspects.foo.bogus = 1;
        expectedError = {
          type = "ThrownError";
          msg = "\"bogus\" is not declared on aspect";
        };
        expr = den.aspects.foo.bogus;
      }
    );

    test-strict-aspect-lists-keys = denTest (
      { den, ... }:
      {
        den.schema.aspect = den.lib.strict;
        den.aspects.foo.bogus = 1;
        expr = builtins.elem "bogus" (builtins.attrNames den.aspects.foo);
        expected = true;
      }
    );

    test-strict-host-all-keys = denTest (
      { den, ... }:
      {
        den.schema.host = den.lib.strict;
        den.hosts.x86_64-linux.igloo = {
          bogus = 1;
          other = 2;
        };
        expectedError = {
          type = "ThrownError";
          msg = "\"bogus\", \"other\" are not declared on host";
        };
        expr = den.hosts.x86_64-linux.igloo.hostName;
      }
    );

    test-cond-nested-path = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.web.loc.city = "oslo";
        den.hosts.x86_64-linux.lab.loc.city = "rome";
        den.users.alice.hosts = [ (den.lib.cond.eq [ "host" "loc" "city" ] "oslo") ];
        expr = builtins.filter (h: den.hosts.x86_64-linux.${h}.users ? alice) [
          "web"
          "lab"
        ];
        expected = [ "web" ];
      }
    );

    test-nh-coverage = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.work.class = "external";
        den.hosts.x86_64-linux.igloo = { };
        den.homes.x86_64-linux.tux = { };
        den.homes.aarch64-linux.tux = { };
        den.homes.x86_64-linux."tux@igloo" = { };
        expr = {
          packages = builtins.attrNames (den.lib.nh.denPackages { } pkgs);
          hosts = map (a: a.name) (den.lib.nh.hostApps { } pkgs);
          homes = builtins.length (den.lib.nh.homeApps { } pkgs);
          shell = builtins.length (den.lib.nh.denShell { } pkgs).buildInputs;
          # The tux wrapper targets the published name `tux@x86_64-linux`.
          tuxTarget = lib.hasInfix "-c tux@x86_64-linux" (den.lib.nh.denPackages { } pkgs).tux.text;
        };
        expected = {
          packages = [
            "igloo"
            "tux"
            "tux-igloo"
          ];
          hosts = [ "igloo" ];
          # Only this system's wrappers: the aarch64-linux tux is left out.
          homes = 2;
          shell = 4;
          tuxTarget = true;
        };
      }
    );

    test-forward-each = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo = {
          includes = [
            (
              { class, aspect-chain }:
              den.lib.forward.forwardEach {
                each = lib.singleton class;
                fromClass = _: "custom";
                intoClass = _: "nixos";
                intoPath = _: [ ];
                fromAspect = _: lib.head aspect-chain;
              }
            )
          ];
          custom.environment.etc.forwarded.text = "from-custom";
        };
        expr = igloo.environment.etc.forwarded.text;
        expected = "from-custom";
      }
    );

    test-instance-registry = denTest (
      { den, ... }:
      {
        expr =
          let
            alice =
              (lib.evalModules {
                modules = [
                  {
                    options.people = den.lib.schema.mkInstanceRegistry { strict = false; } den.schema.user;
                    config.people.alice.team = "ops";
                  }
                ];
              }).config.people.alice;
          in
          {
            inherit (alice) name team;
            hasId = alice ? id_hash;
          };
        expected = {
          name = "alice";
          team = "ops";
          hasId = true;
        };
      }
    );

    test-building-blocks = denTest (
      { den, ... }:
      let
        inherit (den.lib.cond)
          all
          eq
          paths
          decide
          ;
        t = all [
          (eq [ "host" "a" ] 1)
          (eq [ "user" "b" ] 2)
        ];
      in
      {
        expr = {
          isCondition = den.lib.cond.isCondition t;
          isPredicate = den.lib.cond.isPredicate (den.lib.cond.predicate "p");
          isRefusal = den.lib.cond.isRefusal t;
          paths = paths t;
          decided = decide "an example" {
            host.a = 1;
            user.b = 2;
          } t;
          mutualKey = den.lib.acceptance.mutualProviderKey { id_hash = "h"; };
          accepts = den.lib.acceptance.accepts { } { id_hash = "h"; } { name = "tux"; };
          acceptanceKey = den.lib.acceptance.isAcceptanceKey "den-user-aspects/x";
          setOf = den.lib.argsName.setOf [
            "b"
            "a"
            "a"
          ];
          strictest = den.lib.enforcement.strictest [
            null
            "lenient"
            "strict"
          ];
          strictestNone = den.lib.enforcement.strictest [ null ];
          removalDate = den.lib.migrations.removalDate;
          nixModule = builtins.attrNames den.lib.nixModule;
          entityKinds = den.lib.schemaUtil.schemaEntityKinds;
          satisfied = den.lib.synthesizePolicies.resolveArgsSatisfied ({ host, ... }: [ ]) { host = 1; };
          unsatisfied = den.lib.synthesizePolicies.resolveArgsSatisfied ({ host, ... }: [ ]) { };
        };
        expected = {
          isCondition = true;
          isPredicate = true;
          isRefusal = false;
          paths = [
            [
              "host"
              "a"
            ]
            [
              "user"
              "b"
            ]
          ];
          decided = true;
          mutualKey = "den-mutual-provider/h";
          accepts = false;
          acceptanceKey = true;
          setOf = "[\"a\",\"b\"]";
          strictest = "strict";
          strictestNone = null;
          removalDate = "2027-01-01";
          nixModule = [
            "_module"
            "imports"
          ];
          entityKinds = [
            "home"
            "host"
            "user"
          ];
          satisfied = true;
          unsatisfied = false;
        };
      }
    );

    test-args-name-refuses = denTest (
      { den, ... }:
      {
        expectedError = {
          type = "ThrownError";
          msg = "must be a list of strings";
        };
        expr = den.lib.argsName.setOf [ 1 ];
      }
    );

    test-without-store-hash-boundaries = denTest (
      { den, ... }:
      let
        hash = "0123456789abcdfghijklmnpqrsvwxyz";
        strip = den.lib.argsName.withoutStoreHash;
      in
      {
        expr = {
          start = strip "${hash}-pkg";
          withStoreDir = strip "${builtins.storeDir}/${hash}-pkg/bin";
          afterParen = strip "(${hash}-pkg)";
          midName = strip "name${hash}-pkg";
        };
        expected = {
          start = "pkg";
          withStoreDir = "pkg/bin";
          afterParen = "(pkg)";
          midName = "name${hash}-pkg";
        };
      }
    );

    test-at-ctx-tags-only = denTest (
      { den, ... }:
      let
        tagged = den.lib.acceptance.atCtx {
          host = "igloo";
          __entityKind = "host";
        } { nixos.environment.etc.x.text = "x"; };
      in
      {
        expr = {
          keepsContent = tagged.nixos.environment.etc.x.text;
          hasHandlers = tagged ? __scopeHandlers;
          handlerKeys = builtins.attrNames tagged.__scopeHandlers;
        };
        expected = {
          keepsContent = "x";
          hasHandlers = true;
          handlerKeys = [ "host" ];
        };
      }
    );
  };
}
