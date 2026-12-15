# The examples and rules in docs/src/content/docs/reference/attributes.mdx. Each consumer writes
# the list it receives as JSON into an /etc file (hosts) or a session variable (homes).
{ denTest, lib, ... }:
let
  # Host consumer of quirk `q`, as JSON at /etc/q.
  hostConsumer = {
    nixos =
      { q, ... }:
      {
        environment.etc.q.text = builtins.toJSON q;
      };
  };
  read = cfg: builtins.fromJSON cfg.environment.etc.q.text;

  # One host, a producer emitting `values`, and a host-scope policy applying `stages` to `q`.
  pipeCase =
    values: mkStages: expected:
    denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.producer.q = values;
        den.aspects.consumer = hostConsumer;
        den.aspects.igloo.includes = [
          den.aspects.producer
          den.aspects.consumer
        ];
        den.policies.p =
          { host, ... }:
          let
            stages = mkStages den.lib.policy.pipe;
          in
          lib.optional (stages != [ ]) (den.lib.policy.pipe.from "q" stages);
        den.default.includes = [ den.policies.p ];
        expr = read igloo;
        inherit expected;
      }
    );
  # Typed quirk values: `preserveHome` declares a submodule type with a
  # required `login` and a defaulted `directories`.
  typedQuirk =
    { lib, ... }:
    {
      den.attributes.preserveHome = {
        description = "per-user directories to preserve";
        type = lib.types.submodule {
          options.login = lib.mkOption { type = lib.types.str; };
          options.directories = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
          };
        };
      };
    };
  typedCase =
    extra: outcome:
    denTest (
      { den, igloo, ... }:
      {
        imports = [
          typedQuirk
          extra
        ];
        den.hosts.x86_64-linux.igloo = { };
        expr = igloo.environment.etc."preserve.json".text or "unread";
      }
      // outcome
    );
  nestedReading = read: {
    den.aspects.igloo.preserveHome = {
      login = "alice";
      directories = [ 1 ];
    };
    den.aspects.igloo.nixos =
      { preserveHome, ... }:
      {
        environment.etc."preserve.json".text = builtins.toJSON (map read preserveHome);
      };
  };
  readPreserve = {
    den.aspects.igloo.nixos =
      { preserveHome, ... }:
      {
        environment.etc."preserve.json".text = builtins.toJSON preserveHome;
      };
  };
  # "Scopes without config": a fleet above igloo emits `homeDirs` and
  # broadcasts it to hosts; igloo's NixOS module (or tux's Home Manager
  # module) reads it.
  fleetValue =
    {
      value,
      hmReader ? false,
    }:
    outcome:
    denTest (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
      in
      {
        den.attributes.homeDirs.description = "settings";
        den.policies.to-fleet = _: [ (resolve.to "fleet" { fleet.name = "fleet"; }) ];
        den.policies.fleet-to-hosts =
          { fleet, ... }:
          lib.concatMap (
            name:
            let
              host = den.hosts.x86_64-linux.${name};
            in
            [
              (resolve.to "host" { inherit host; })
              (instantiate host)
            ]
          ) (builtins.attrNames den.hosts.x86_64-linux);
        den.policies.broadcast =
          {
            fleet,
            host ? null,
            ...
          }:
          lib.optional (host == null) (
            pipe.from "homeDirs" [
              (pipe.broadcast (
                {
                  host,
                  user ? null,
                  ...
                }:
                user == null
              ))
            ]
          );
        den.aspects.fleetvals.homeDirs = value;
        den.schema.flake.includes = [ den.policies.to-fleet ];
        den.schema.fleet.includes = [
          den.policies.fleet-to-hosts
          den.policies.broadcast
          den.aspects.fleetvals
        ];
        den.schema.flake-system.excludes = [
          den.policies.system-to-os-outputs
          den.policies.system-to-hm-outputs
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.nixos =
          { homeDirs, ... }:
          {
            options.hostSees = lib.mkOption { type = lib.types.raw; };
            config.hostSees = homeDirs;
          };
        den.aspects.tux.homeManager =
          { homeDirs, ... }:
          {
            options.userSees = lib.mkOption { type = lib.types.raw; };
            config.userSees = homeDirs;
          };
        expr = if hmReader then tuxHm.userSees else igloo.hostSees;
      }
      // outcome
    );
  readsAtFleet = arg: {
    expectedError = {
      type = "ThrownError";
      msg = "den\\.attributes\\.homeDirs \\(emitted by fleetvals at fleet=fleet\\) reads `${arg}`, but a fleet scope has no config of its own";
    };
  };
  errCase =
    mkStages: typ: msg:
    denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.producer.q = [ "a" ];
        den.aspects.igloo.includes = [
          den.aspects.producer
          hostConsumer
        ];
        den.policies.p = { host, ... }: [ (den.lib.policy.pipe.from "q" (mkStages den.lib.policy.pipe)) ];
        den.default.includes = [ den.policies.p ];
        expectedError = {
          type = typ;
          inherit msg;
        };
        expr = read igloo;
      }
    );
in
{
  flake.tests.docs-attributes-ref = {
    test-filter = pipeCase [ 1 2 3 4 ] (pipe: [ (pipe.filter (n: n > 2)) ]) [
      3
      4
    ];
    test-transform = pipeCase [ 1 2 ] (pipe: [ (pipe.transform (n: n * 10)) ]) [
      10
      20
    ];
    test-fold = pipeCase [ 10 20 30 ] (pipe: [ (pipe.fold (acc: n: acc + n) 0) ]) [ 60 ];
    test-append = pipeCase [ "a" "b" ] (pipe: [ (pipe.append "default") ]) [
      "a"
      "b"
      "default"
    ];
    test-for = pipeCase [ "a" "b" "c" ] (pipe: [ (pipe.for lib.reverseList) ]) [
      "c"
      "b"
      "a"
    ];
    test-as-self = errCase (pipe: [ (pipe.as "q") ]) "ThrownError" "targets its own pipe";
    test-two-for = pipeCase [ "a" ] (pipe: [
      (pipe.for lib.id)
      (pipe.for lib.id)
    ]) [ "a" ];
    test-two-for-policies = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.producer.q = [
          "a"
          "b"
        ];
        den.aspects.igloo.includes = [
          den.aspects.producer
          hostConsumer
        ];
        den.policies.p1 =
          { host, ... }: [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.for lib.reverseList) ]) ];
        den.policies.p2 =
          { host, ... }: [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.for lib.id) ]) ];
        den.schema.host.includes = [
          den.policies.p1
          den.policies.p2
        ];
        expr = read igloo;
        expectedError = {
          type = "ThrownError";
          msg = "multiple pipe.for on 'q'";
        };
      }
    );
    test-flatten =
      pipeCase
        [
          [
            1
            2
          ]
        ]
        (pipe: [ ])
        [
          [
            1
            2
          ]
        ];
    test-none = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo.includes = [ hostConsumer ];
        expr = read igloo;
        expected = [ ];
      }
    );
    test-function-values = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.a.q = { host, ... }: host.name;
        den.aspects.b.q = _: "underscore";
        den.aspects.igloo.includes = [
          den.aspects.a
          den.aspects.b
          hostConsumer
        ];
        expr = read igloo;
        expected = [
          "igloo"
          "underscore"
        ];
      }
    );
    test-name-field = denTest (
      { den, ... }:
      {
        den.attributes.firewall.description = "Firewall port declarations";
        expr = den.attributes.firewall;
        expected = {
          description = "Firewall port declarations";
          name = "firewall";
        };
      }
    );
    test-collision = denTest (
      { den, ... }:
      {
        den.attributes.nixos.description = "clashes with a class";
        expr = builtins.attrNames den.attributes;
        expectedError = {
          type = "ThrownError";
          msg = "den: den.classes and den.attributes both define 'nixos'; use distinct names.";
        };
      }
    );
    test-as = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.src.description = "source";
        den.attributes.q.description = "target";
        den.aspects.producer.src = [
          1
          2
        ];
        den.aspects.consumer.nixos =
          { q, src, ... }:
          {
            environment.etc.q.text = builtins.toJSON { inherit q src; };
          };
        den.aspects.igloo.includes = [
          den.aspects.producer
          den.aspects.consumer
        ];
        den.policies.p =
          { host, ... }:
          [
            (den.lib.policy.pipe.from "src" [
              (den.lib.policy.pipe.transform (n: n * 10))
              (den.lib.policy.pipe.as "q")
            ])
          ];
        den.default.includes = [ den.policies.p ];
        expr = read igloo;
        expected = {
          q = [
            10
            20
          ];
          src = [
            1
            2
          ];
        };
      }
    );
    test-expose = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users = {
          tux = { };
          pingu = { };
        };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo = {
          q = "from-host";
          includes = [ hostConsumer ];
        };
        den.aspects.tux.q = "from-tux";
        den.aspects.pingu.q = "from-pingu";
        den.policies.up = { user, ... }: [ (den.lib.policy.pipe.from "q" [ den.lib.policy.pipe.expose ]) ];
        den.schema.user.includes = [ den.policies.up ];
        expr = lib.sort (a: b: a < b) (read igloo);
        expected = [
          "from-host"
          "from-pingu"
          "from-tux"
        ];
      }
    );
    test-collect = denTest (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux = {
          igloo.users.tux = { };
          iceberg.users.tux = { };
        };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo = {
          q = "igloo";
          includes = [ hostConsumer ];
        };
        den.aspects.iceberg.q = "iceberg";
        den.aspects.tux.q = "tux";
        den.policies.c =
          { host, ... }:
          lib.optional (host.name == "igloo") (
            den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.collect ({ host, ... }: true)) ]
          );
        den.schema.host.includes = [ den.policies.c ];
        expr = lib.sort (a: b: a < b) (read config.flake.nixosConfigurations.igloo.config);
        expected = [
          "iceberg"
          "igloo"
        ];
      }
    );
    test-collect-no-entity-args = denTest (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux = {
          igloo.users.tux = { };
          iceberg.users.tux = { };
        };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo = {
          q = "igloo";
          includes = [ hostConsumer ];
        };
        den.aspects.iceberg.q = "iceberg";
        den.policies.c =
          { host, ... }:
          lib.optional (host.name == "igloo") (
            den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.collect (_: true)) ]
          );
        den.schema.host.includes = [ den.policies.c ];
        expr = lib.sort (a: b: a < b) (read config.flake.nixosConfigurations.igloo.config);
        expected = [ "igloo" ];
      }
    );
    test-collect-all = denTest (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux = {
          igloo.users.tux = { };
          iceberg.users.tux = { };
        };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo.includes = [ hostConsumer ];
        den.aspects.tux.q = { host, ... }: "tux@${host.name}";
        den.policies.c =
          { host, ... }:
          lib.optional (host.name == "igloo") (
            den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.collectAll ({ user, ... }: true)) ]
          );
        den.schema.host.includes = [ den.policies.c ];
        expr = lib.sort (a: b: a < b) (read config.flake.nixosConfigurations.igloo.config);
        expected = [
          "tux@iceberg"
          "tux@igloo"
        ];
      }
    );
    test-provenance = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo = {
          q = "local";
          nixos =
            { q, ... }:
            {
              environment.etc.q.text = builtins.toJSON (
                map (r: {
                  inherit (r) value;
                  host = r.source.host.name or null;
                  keys = builtins.attrNames r;
                }) q
              );
            };
        };
        den.policies.p =
          { host, ... }: [ (den.lib.policy.pipe.from "q" [ den.lib.policy.pipe.withProvenance ]) ];
        den.schema.host.includes = [ den.policies.p ];
        expr = read igloo;
        expected = [
          {
            host = "igloo";
            keys = [
              "source"
              "value"
            ];
            value = "local";
          }
        ];
      }
    );
    test-to = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.producer.q = [
          1
          2
        ];
        den.aspects.target.nixos =
          { q, ... }:
          {
            environment.etc.target.text = builtins.toJSON q;
          };
        den.aspects.other.nixos =
          { q, ... }:
          {
            environment.etc.other.text = builtins.toJSON q;
          };
        den.aspects.igloo.includes = [
          den.aspects.producer
          den.aspects.target
          den.aspects.other
        ];
        den.policies.p =
          { host, ... }:
          [
            (den.lib.policy.pipe.from "q" [
              (den.lib.policy.pipe.transform (n: n * 10))
              (den.lib.policy.pipe.to [ den.aspects.target ])
            ])
          ];
        den.default.includes = [ den.policies.p ];
        expr = {
          target = builtins.fromJSON igloo.environment.etc.target.text;
          other = builtins.fromJSON igloo.environment.etc.other.text;
        };
        expected = {
          other = [
            1
            2
          ];
          target = [
            10
            20
          ];
        };
      }
    );
    test-broadcast = denTest (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo.q = "from-host";
        den.aspects.tux.homeManager =
          { q, ... }:
          {
            home.sessionVariables.Q = builtins.toJSON q;
          };
        den.policies.b =
          { host, ... }:
          [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.broadcast ({ user, ... }: true)) ]) ];
        den.schema.host.includes = [ den.policies.b ];
        expr = builtins.fromJSON tuxHm.home.sessionVariables.Q;
        expected = [ "from-host" ];
      }
    );
    test-host-pool-to-silent-users = denTest (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo.q = "from-host";
        den.aspects.tux.homeManager =
          { q, ... }:
          {
            home.sessionVariables.Q = builtins.toJSON q;
          };
        den.policies.p =
          { host, ... }: [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.transform lib.id) ]) ];
        den.schema.host.includes = [ den.policies.p ];
        expr = builtins.fromJSON tuxHm.home.sessionVariables.Q;
        expected = [ "from-host" ];
      }
    );
    test-no-policy-user-scope = denTest (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo.q = "from-host";
        den.aspects.tux.homeManager =
          { q, ... }:
          {
            home.sessionVariables.Q = builtins.toJSON q;
          };
        expr = builtins.fromJSON tuxHm.home.sessionVariables.Q;
        expected = [ ];
      }
    );
    test-config-thunk = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo = {
          nixos.networking.hostName = "thunked";
          q = { config, ... }: config.networking.hostName;
          includes = [ hostConsumer ];
        };
        den.policies.p =
          { host, ... }: [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.transform (s: "${s}!")) ]) ];
        den.schema.host.includes = [ den.policies.p ];
        expr = read igloo;
        expected = [ "thunked!" ];
      }
    );
    test-filter-on-config-thunk = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo = {
          nixos.networking.hostName = "igloo";
          q = { config, ... }: config.networking.hostName;
          includes = [
            hostConsumer
            den.aspects.extra
          ];
        };
        den.aspects.extra.q = "keep";
        den.policies.p =
          { host, ... }:
          [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.filter (s: s != "igloo")) ]) ];
        den.schema.host.includes = [ den.policies.p ];
        expr = read igloo;
        expected = [ "keep" ];
      }
    );
    test-for-twice-in-one-policy-throws = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.producer.q = [
          "a"
          "b"
        ];
        den.aspects.igloo.includes = [
          den.aspects.producer
          hostConsumer
        ];
        den.policies.p =
          { host, ... }:
          [
            (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.for lib.reverseList) ])
            (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.for lib.id) ])
          ];
        den.schema.host.includes = [ den.policies.p ];
        expectedError = {
          type = "ThrownError";
          msg = "multiple pipe.for on 'q'";
        };
        expr = read igloo;
      }
    );
    test-for-effect-skips-other-effects = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.producer.q = [
          "a"
          "b"
        ];
        den.aspects.igloo.includes = [
          den.aspects.producer
          hostConsumer
        ];
        den.policies.p1 =
          { host, ... }: [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.for lib.reverseList) ]) ];
        den.policies.p2 =
          { host, ... }: [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.transform (s: "${s}!")) ]) ];
        den.schema.host.includes = [
          den.policies.p1
          den.policies.p2
        ];
        expr = read igloo;
        expected = [
          "b"
          "a"
        ];
      }
    );
    test-empty-pool-append = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo.includes = [ hostConsumer ];
        den.policies.p =
          { host, ... }: [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.append "synthetic") ]) ];
        den.schema.host.includes = [ den.policies.p ];
        expr = read igloo;
        expected = [ "synthetic" ];
      }
    );
    test-broadcast-transforms-either-side = denTest (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo.q = "v";
        den.aspects.tux.homeManager =
          { q, ... }:
          {
            home.sessionVariables.Q = builtins.toJSON q;
          };
        den.policies.b =
          { host, ... }:
          [
            (den.lib.policy.pipe.from "q" [
              (den.lib.policy.pipe.transform (s: "${s}-before"))
              (den.lib.policy.pipe.broadcast ({ user, ... }: true))
              (den.lib.policy.pipe.transform (s: "${s}-after"))
            ])
          ];
        den.schema.host.includes = [ den.policies.b ];
        expr = builtins.fromJSON tuxHm.home.sessionVariables.Q;
        expected = [ "v-before-after" ];
      }
    );
    test-broadcast-receiver-transforms-own = denTest (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo.q = "v";
        den.aspects.tux = {
          q = "own";
          homeManager =
            { q, ... }:
            {
              home.sessionVariables.Q = builtins.toJSON q;
            };
        };
        den.policies.b =
          { host, ... }:
          [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.broadcast ({ user, ... }: true)) ]) ];
        den.policies.recv =
          { user, ... }:
          [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.transform (s: "${s}-recv")) ]) ];
        den.schema.host.includes = [ den.policies.b ];
        den.schema.user.includes = [ den.policies.recv ];
        expr = lib.sort (a: b: a < b) (builtins.fromJSON tuxHm.home.sessionVariables.Q);
        expected = [
          "own-recv"
          "v"
        ];
      }
    );
    test-broadcast-excludes-exposed = denTest (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux = {
          igloo.users.tux = { };
          iceberg = { };
        };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo.q = "igloo-own";
        den.aspects.tux.q = "tux-up";
        den.aspects.iceberg.includes = [ hostConsumer ];
        den.policies.up = { user, ... }: [ (den.lib.policy.pipe.from "q" [ den.lib.policy.pipe.expose ]) ];
        den.policies.b =
          { host, ... }:
          lib.optional (host.name == "igloo") (
            den.lib.policy.pipe.from "q" [
              (den.lib.policy.pipe.broadcast ({ host, ... }: host.name == "iceberg"))
            ]
          );
        den.schema.user.includes = [ den.policies.up ];
        den.schema.host.includes = [ den.policies.b ];
        expr = read config.flake.nixosConfigurations.iceberg.config;
        expected = [ "igloo-own" ];
      }
    );
    test-collect-config-thunk-cross-host = denTest (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux = {
          igloo.users.tux = { };
          iceberg.users.tux = { };
        };
        den.attributes.q.description = "probe quirk";
        den.aspects.iceberg = {
          nixos.networking.hostName = "iceberg-os";
          q = { config, host, ... }: "${host.name}:${config.networking.hostName}";
        };
        den.aspects.igloo.includes = [ hostConsumer ];
        den.policies.c =
          { host, ... }:
          lib.optional (host.name == "igloo") (
            den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.collect ({ host, ... }: true)) ]
          );
        den.schema.host.includes = [ den.policies.c ];
        expr = read config.flake.nixosConfigurations.igloo.config;
        expected = [ "iceberg:iceberg-os" ];
      }
    );
    test-config-thunk-hm = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.igloo.nixos.networking.hostName = "igloo-os";
        den.aspects.tux.q =
          { config, osConfig, ... }: "${config.home.username}@${osConfig.networking.hostName}";
        den.aspects.tux.includes = [ den._.define-user ];
        den.aspects.igloo.includes = [ hostConsumer ];
        den.policies.up = { user, ... }: [ (den.lib.policy.pipe.from "q" [ den.lib.policy.pipe.expose ]) ];
        den.schema.user.includes = [ den.policies.up ];
        expr = read igloo;
        expected = [ "tux@igloo-os" ];
      }
    );
  };

  # tryEval cannot catch a type error, so only `just ci-deep` judges this cell.
  flake.tests.docs-attributes-ref-typed = {
    # A value that fits reaches its readers with the type's defaults filled in.
    test-typed-value-fits-with-defaults =
      typedCase
        {
          imports = [ readPreserve ];
          den.aspects.igloo.preserveHome = {
            login = "alice";
          };
        }
        {
          expected = builtins.toJSON [
            {
              directories = [ ];
              login = "alice";
            }
          ];
        };
    # A value that doesn't fit fails, naming its aspect and scope in the
    # option path.
    test-typed-value-missing-field =
      typedCase
        {
          imports = [ readPreserve ];
          den.aspects.igloo.preserveHome = {
            directories = [ ".ssh" ];
          };
        }
        {
          expectedError = {
            type = "ThrownError";
            msg = "den\\.attributes\\.preserveHome\\.\"igloo at host=igloo[^\"]*\"\\.login.*has no value defined";
          };
        };
    # The check runs when the emitting host is evaluated: with no reader,
    # listing the flake's nixosConfigurations still fails.
    test-typed-value-checked-without-reader = denTest (
      { den, config, ... }:
      {
        imports = [ typedQuirk ];
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo.preserveHome = {
          directories = [ ".ssh" ];
        };
        expr = builtins.attrNames config.flake.nixosConfigurations;
        expectedError = {
          type = "ThrownError";
          msg = "den\\.attributes\\.preserveHome\\.\"igloo at host=igloo[^\"]*\"\\.login.*has no value defined";
        };
      }
    );
    # Top-level fields are checked with the value; a nested value only when
    # it's read. `directories` holds a number, not a string.
    test-typed-nested-unread-passes = typedCase (nestedReading (e: e.login)) {
      expected = builtins.toJSON [ "alice" ];
    };
    test-typed-nested-read-fails = typedCase (nestedReading (e: e.directories)) {
      expectedError = {
        type = "ThrownError";
        msg = "preserveHome\\.\"igloo at [^\"]*\"\\.directories.*is not of type";
      };
    };
    # Values a pipe stage makes are new results and aren't checked.
    test-typed-pipe-results-unchecked = typedCase (
      { den, ... }:
      {
        imports = [ readPreserve ];
        den.aspects.igloo.preserveHome = {
          login = "alice";
        };
        den.policies.label =
          { host, ... }:
          [
            (den.lib.policy.pipe.from "preserveHome" [ (den.lib.policy.pipe.transform (v: v.login)) ])
          ];
        den.aspects.igloo.includes = [ den.policies.label ];
      }
    ) { expected = builtins.toJSON [ "alice" ]; };
    # A quirk declared by its description alone.
    test-description-shorthand = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.attributes.persist = "System paths to keep";
        den.aspects.igloo = {
          persist = [ "/var/lib/nixos" ];
          nixos =
            { persist, ... }:
            {
              environment.etc."persist.json".text = builtins.toJSON persist;
            };
        };
        expr = {
          inherit (den.attributes.persist) description;
          read = builtins.fromJSON igloo.environment.etc."persist.json".text;
        };
        expected = {
          description = "System paths to keep";
          read = [ "/var/lib/nixos" ];
        };
      }
    );
  };

  flake.tests.docs-attributes-ref-configless = {
    # Reading config, or a parent config, at a fleet fails, naming it.
    test-fleet-value-reads-config = fleetValue {
      value = { config, ... }: [ config.networking.hostName ];
    } (readsAtFleet "config");
    test-fleet-value-reads-parent-config = fleetValue {
      hmReader = true;
      value = { osConfig, ... }: [ osConfig.networking.hostName ];
    } (readsAtFleet "osConfig");
    # Taking config without reading it is fine.
    test-fleet-value-takes-config-unread = fleetValue {
      value = { config, ... }: [ "fleet-wide" ];
    } { expected = [ "fleet-wide" ]; };
    # Taking osConfig without reading it, or config as an optional argument,
    # works too.
    test-fleet-value-takes-parent-config-unread = fleetValue {
      hmReader = true;
      value = { osConfig, ... }: [ "fleet-wide" ];
    } { expected = [ "fleet-wide" ]; };
    test-fleet-value-takes-optional-config = fleetValue {
      value =
        {
          config ? null,
          ...
        }:
        [ "optional" ];
    } { expected = [ "optional" ]; };
    # A value that doesn't take config is unaffected.
    test-fleet-value-without-config = fleetValue {
      value = [ "plain" ];
    } { expected = [ "plain" ]; };
  };

  flake.tests.docs-attributes-ref-nix-unit.test-for-attrset = errCase (pipe: [
    (pipe.for (vals: {
      x = vals;
    }))
  ]) "TypeError" "expected a list but found";
}
