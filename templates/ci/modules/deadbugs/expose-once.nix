# An exposed value that no stage changed keeps the identity of its origin:
# the aspect that emitted it and the scope it was emitted in. However many
# exposes carry it up, it is delivered once, as a named aspect reached twice
# applies once. A filter only selects, so it keeps identity; a transform,
# fold, append or for makes a new result, which delivers on its own.
{ denTest, lib, ... }:
let
  cell =
    {
      policies,
      secondOrigin ? false,
      secondTwice ? false,
      tuxQ ? [
        "a"
        "b"
      ],
      sorted ? true,
      extraTux ? { },
      qType ? null,
      expectedError ? null,
      secondQ ? [ "a" ],
    }:
    expected:
    denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q = {
          description = "probe quirk";
        }
        // lib.optionalAttrs (qType != null) { type = qType; };
        den.aspects = {
          tux = extraTux // {
            q = tuxQ;
            includes =
              (extraTux.includes or [ ])
              ++ lib.optional secondOrigin den.aspects.second
              ++ lib.optional secondTwice den.aspects.second;
          };
          second.q = secondQ;
          igloo.nixos =
            { q, ... }:
            {
              options.hostSees = lib.mkOption { type = lib.types.raw; };
              config.hostSees = if sorted then lib.sort (x: y: x < y) q else q;
            };
        };
        den.policies = lib.mapAttrs (
          _: stages:
          { user, ... }:
          [
            (den.lib.policy.pipe.from "q" (stages den.lib.policy.pipe))
          ]
        ) policies;
        den.schema.user.includes = map (n: den.policies.${n}) (builtins.attrNames policies);
        expr = igloo.hostSees;
      }
      // (if expectedError != null then { inherit expectedError; } else { inherit expected; })
    );
  bare = pipe: [ pipe.expose ];
  only = n: pipe: [
    (pipe.filter (v: v == n))
    pipe.expose
  ];
  oneOf = ns: pipe: [
    (pipe.filter (v: builtins.elem v ns))
    pipe.expose
  ];
  # A typed element whose type fills a default, for dedup over checked values.
  portType = lib.types.submodule {
    options.name = lib.mkOption { type = lib.types.str; };
    options.port = lib.mkOption {
      type = lib.types.int;
      default = 22;
    };
  };
  named = ns: pipe: [
    (pipe.filter (v: builtins.elem v.name ns))
    pipe.expose
  ];
  ports = [
    { name = "a"; }
    { name = "b"; }
    { name = "c"; }
  ];
  checkedPorts =
    map
      (n: {
        name = n;
        port = 22;
      })
      [
        "a"
        "b"
        "c"
      ];
  # A pet emits a typed list; two filter-only routes at the pet overlap, and
  # the user relays everything with one more filter-only hop.
  twoHopCell =
    {
      userStages ? named [
        "a"
        "b"
        "c"
      ],
      expected ? [
        "a"
        "b"
        "c"
      ],
    }:
    tuxValue:
    denTest (
      { den, igloo, ... }:
      let
        inherit (den.lib.policy) pipe resolve;
      in
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.pet = {
          isEntity = true;
          parent = "user";
        };
        den.attributes.q = {
          description = "probe quirk";
          type = portType;
        };
        den.aspects.rexvals.q = tuxValue;
        den.policies.tux-pets = { user, ... }: [ (resolve.to "pet" { pet.name = "rex"; }) ];
        den.policies.pet-ab = _: [ (pipe.from "q" (named [ "a" "b" ] pipe)) ];
        den.policies.pet-bc = _: [ (pipe.from "q" (named [ "b" "c" ] pipe)) ];
        den.policies.user-all = _: [ (pipe.from "q" (userStages pipe)) ];
        den.schema.user.includes = [
          den.policies.tux-pets
          den.policies.user-all
        ];
        den.schema.pet.includes = [
          den.policies.pet-ab
          den.policies.pet-bc
          den.aspects.rexvals
        ];
        den.aspects.igloo.nixos =
          { q, ... }:
          {
            options.hostSees = lib.mkOption { type = lib.types.raw; };
            config.hostSees = map (v: v.name) q;
          };
        expr = igloo.hostSees;
        inherit expected;
      }
    );
  shout = pipe: [
    (pipe.transform (v: "${v}!"))
    pipe.expose
  ];
  # Two hosts, each with a user named tux; igloo also has pingu. A shared
  # aspect emits `q`.
  fleet =
    { sharedOn, read }:
    denTest (
      { den, igloo, ... }:
      let
        inherit (den.lib.policy) pipe;
      in
      {
        den.hosts.x86_64-linux = {
          igloo.users = {
            tux = { };
            pingu = { };
          };
          iceberg.users.tux = { };
        };
        den.attributes.q.description = "probe quirk";
        den.aspects.shared.q = [ "s" ];
        den.policies.collect-q =
          { host, ... }:
          lib.optional (read == "collectAll") (
            pipe.from "q" [
              (pipe.collectAll (if sharedOn == "user" then ({ user, ... }: true) else ({ host, ... }: true)))
            ]
          );
        den.policies.expose-q =
          { user, ... }: lib.optional (read == "expose") (pipe.from "q" [ pipe.expose ]);
        den.schema.host.includes = [
          den.policies.collect-q
        ]
        ++ lib.optional (sharedOn == "host") den.aspects.shared;
        den.schema.user.includes = [
          den.policies.expose-q
        ]
        ++ lib.optional (sharedOn == "user") den.aspects.shared;
        den.aspects.igloo.nixos =
          { q, ... }:
          {
            options.hostSees = lib.mkOption { type = lib.types.raw; };
            config.hostSees = q;
          };
        expr = igloo.hostSees;
      }
    );
in
{
  flake.tests.expose-once = {
    test-single-expose = cell { policies.p = bare; } [
      "a"
      "b"
    ];

    # The battery beside a user's own expose, and the like: once.
    test-two-policies-same-origin-once =
      cell
        {
          policies = {
            p = bare;
            r = bare;
          };
        }
        [
          "a"
          "b"
        ];

    # A filter selects origin values unchanged: different selections stay
    # distinct, the same selection twice is still one origin.
    test-filter-subsets-distinct =
      cell
        {
          policies = {
            p = only "a";
            r = only "b";
          };
        }
        [
          "a"
          "b"
        ];
    test-same-filter-twice-once = cell {
      policies = {
        p = only "a";
        r = only "a";
      };
    } [ "a" ];

    # A transform makes a new result, which delivers beside the original.
    test-transform-delivers-separately =
      cell
        {
          policies = {
            p = bare;
            r = shout;
          };
        }
        [
          "a"
          "a!"
          "b"
          "b!"
        ];
    test-two-transforms-both-deliver =
      cell
        {
          policies = {
            p = shout;
            r = shout;
          };
        }
        [
          "a!"
          "a!"
          "b!"
          "b!"
        ];

    # Dedup is by origin, not by value: equal values from two named aspects
    # are two origins. (Two ANONYMOUS inline aspects in one scope share an
    # identity and already lose the second at emission, #868; dedup by origin
    # adds no loss of its own.)
    test-equal-values-two-origins =
      cell
        {
          policies.p = bare;
          secondOrigin = true;
        }
        [
          "a"
          "a"
          "b"
        ];

    # Origin is the emitting aspect in its FULL emitting context (every entity
    # binding of the scope). The same aspect in two users' scopes on one host:
    # both values arrive. (Sibling scopes never meet in one dedup join; the
    # relay cell below is the one a coarser key would break.)
    test-same-aspect-two-users-one-host =
      fleet {
        sharedOn = "user";
        read = "expose";
      }
      // {
        expected = [
          "s"
          "s"
        ];
      };
    # A fleet collector gets one value per host, and one per user, even where
    # two users share a name on different hosts.
    test-fleet-one-value-per-host =
      fleet {
        sharedOn = "host";
        read = "collectAll";
      }
      // {
        expected = [
          "s"
          "s"
        ];
      };
    test-same-user-name-two-hosts =
      fleet {
        sharedOn = "user";
        read = "collectAll";
      }
      // {
        expected = [
          "s"
          "s"
          "s"
        ];
      };

    # The same aspect included twice in one context is one origin.
    test-same-aspect-twice-one-context =
      cell
        {
          policies.p = bare;
          secondOrigin = true;
          secondTwice = true;
        }
        [
          "a"
          "a"
          "b"
        ];

    # The decisive case for context in the key: two pets under tux include the
    # same aspect and expose to tux, which relays both up. At tux's join they
    # are two origins (each pet's scope), so the host gets both.
    test-relay-same-aspect-two-contexts = denTest (
      { den, igloo, ... }:
      let
        inherit (den.lib.policy) pipe resolve;
      in
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.pet = {
          isEntity = true;
          parent = "user";
        };
        den.attributes.q.description = "probe quirk";
        den.aspects.shared.q = [ "s" ];
        den.policies.tux-pets =
          { user, ... }:
          map (n: resolve.to "pet" { pet.name = n; }) [
            "rex"
            "fido"
          ];
        den.policies.expose-q = _: [ (pipe.from "q" [ pipe.expose ]) ];
        den.schema.user.includes = [
          den.policies.tux-pets
          den.policies.expose-q
        ];
        den.schema.pet.includes = [
          den.policies.expose-q
          den.aspects.shared
        ];
        den.aspects.igloo.nixos =
          { q, ... }:
          {
            options.hostSees = lib.mkOption { type = lib.types.raw; };
            config.hostSees = q;
          };
        expr = igloo.hostSees;
        expected = [
          "s"
          "s"
        ];
      }
    );

    # A config-dependent value (it reads `config`) is resolved only where it's
    # consumed, but its origin is known where it's emitted: it dedupes by
    # origin like any unchanged value, and a filter on it waits for `config`.
    test-config-dependent-two-policies-once = cell {
      policies = {
        p = bare;
        r = bare;
      };
      tuxQ = [ ({ config, ... }: "c") ];
    } [ "c" ];
    test-config-dependent-same-filter-twice-once = cell {
      policies = {
        p = only "c";
        r = only "c";
      };
      tuxQ = [
        ({ config, ... }: "c")
        ({ config, ... }: "d")
      ];
    } [ "c" ];
    test-config-dependent-filter-subsets-distinct =
      cell
        {
          policies = {
            p = only "c";
            r = only "d";
          };
          tuxQ = [
            ({ config, ... }: "c")
            ({ config, ... }: "d")
          ];
        }
        [
          "c"
          "d"
        ];

    # The same two cases for a config-dependent value.
    test-config-dependent-relay-two-contexts = denTest (
      { den, igloo, ... }:
      let
        inherit (den.lib.policy) pipe resolve;
      in
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.pet = {
          isEntity = true;
          parent = "user";
        };
        den.attributes.q.description = "probe quirk";
        den.aspects.shared.q = [ ({ config, ... }: "s") ];
        den.policies.tux-pets =
          { user, ... }:
          map (n: resolve.to "pet" { pet.name = n; }) [
            "rex"
            "fido"
          ];
        den.policies.expose-q = _: [ (pipe.from "q" [ pipe.expose ]) ];
        den.policies.expose-q-again = _: [ (pipe.from "q" [ pipe.expose ]) ];
        den.schema.user.includes = [
          den.policies.tux-pets
          den.policies.expose-q
        ];
        den.schema.pet.includes = [
          den.policies.expose-q
          den.policies.expose-q-again
          den.aspects.shared
        ];
        den.aspects.igloo.nixos =
          { q, ... }:
          {
            options.hostSees = lib.mkOption { type = lib.types.raw; };
            config.hostSees = q;
          };
        expr = igloo.hostSees;
        expected = [
          "s"
          "s"
        ];
      }
    );
    test-config-dependent-once-with-provenance = denTest (
      { den, igloo, ... }:
      let
        inherit (den.lib.policy) pipe;
      in
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe quirk";
        den.aspects.tux.q = [ ({ config, ... }: "c") ];
        den.policies.p = { user, ... }: [ (pipe.from "q" [ pipe.expose ]) ];
        den.policies.r = { user, ... }: [ (pipe.from "q" [ pipe.expose ]) ];
        den.policies.host-q = { host, ... }: [ (pipe.from "q" [ pipe.withProvenance ]) ];
        den.schema.user.includes = [
          den.policies.p
          den.policies.r
        ];
        den.schema.host.includes = [ den.policies.host-q ];
        den.aspects.igloo.nixos =
          { q, ... }:
          {
            options.hostSees = lib.mkOption { type = lib.types.raw; };
            config.hostSees = map (e: {
              inherit (e) value;
              user = e.source.user.name or null;
            }) q;
          };
        expr = igloo.hostSees;
        expected = [
          {
            value = "c";
            user = "tux";
          }
        ];
      }
    );

    # One config-dependent emission that yields a list, split by two routes
    # that overlap: each element arrives once, whichever route selects it, and
    # in the order a plain list gives.
    test-list-two-overlapping-routes =
      cell
        {
          policies = {
            p = oneOf [
              "a"
              "b"
            ];
            r = oneOf [
              "b"
              "c"
            ];
          };
          tuxQ = [
            "a"
            "b"
            "c"
          ];
          sorted = false;
        }
        [
          "a"
          "b"
          "c"
        ];
    test-list-two-overlapping-routes-reversed =
      cell
        {
          policies = {
            p = oneOf [
              "b"
              "c"
            ];
            r = oneOf [
              "a"
              "b"
            ];
          };
          tuxQ = [
            "a"
            "b"
            "c"
          ];
          sorted = false;
        }
        [
          "b"
          "c"
          "a"
        ];
    test-config-dependent-list-two-overlapping-routes =
      cell
        {
          policies = {
            p = oneOf [
              "a"
              "b"
            ];
            r = oneOf [
              "b"
              "c"
            ];
          };
          tuxQ =
            { config, ... }:
            [
              "a"
              "b"
              "c"
            ];
          sorted = false;
        }
        [
          "a"
          "b"
          "c"
        ];
    test-config-dependent-list-two-overlapping-routes-reversed =
      cell
        {
          policies = {
            p = oneOf [
              "b"
              "c"
            ];
            r = oneOf [
              "a"
              "b"
            ];
          };
          tuxQ =
            { config, ... }:
            [
              "a"
              "b"
              "c"
            ];
          sorted = false;
        }
        [
          "b"
          "c"
          "a"
        ];
    # Equal values from distinct elements of one list both arrive.
    test-config-dependent-list-equal-elements =
      cell
        {
          policies = {
            p = oneOf [ "a" ];
            r = oneOf [ "a" ];
          };
          tuxQ =
            { config, ... }:
            [
              "a"
              "a"
            ];
          sorted = false;
        }
        [
          "a"
          "a"
        ];

    # An anonymous inline include has no identity of its own, so its values
    # carry no origin: they're never merged with another value, even if that
    # means an unchanged one arrives once per expose.
    test-anonymous-includes-both-arrive =
      cell
        {
          policies.p = bare;
          tuxQ = [ ];
          extraTux.includes = [
            { q = [ "a" ]; }
            { q = [ "b" ]; }
          ];
        }
        [
          "a"
          "b"
        ];
    test-anonymous-includes-not-merged =
      cell
        {
          policies = {
            p = bare;
            r = bare;
          };
          tuxQ = [ ];
          extraTux.includes = [
            { q = [ "a" ]; }
            { q = [ "b" ]; }
          ];
        }
        [
          "a"
          "a"
          "b"
          "b"
        ];
    # Origin dedup composes with typed values: each element is checked and its
    # default filled at the source, and an element both routes carry arrives once.
    test-typed-list-two-overlapping-routes = cell {
      policies = {
        p = named [
          "a"
          "b"
        ];
        r = named [
          "b"
          "c"
        ];
      };
      qType = portType;
      tuxQ = ports;
      sorted = false;
    } checkedPorts;
    test-typed-config-dependent-list-two-overlapping-routes = cell {
      policies = {
        p = named [
          "a"
          "b"
        ];
        r = named [
          "b"
          "c"
        ];
      };
      qType = portType;
      tuxQ = { config, ... }: ports;
      sorted = false;
    } checkedPorts;
    # An equal typed element from a second aspect is a distinct origin: both arrive.
    test-typed-equal-values-two-origins-both-arrive =
      cell
        {
          policies = {
            p = named [
              "a"
              "b"
            ];
            r = named [
              "b"
              "c"
            ];
          };
          qType = portType;
          tuxQ = ports;
          secondOrigin = true;
          secondQ = [ { name = "a"; } ];
          sorted = false;
        }
        [
          {
            name = "a";
            port = 22;
          }
          {
            name = "b";
            port = 22;
          }
          {
            name = "a";
            port = 22;
          }
          {
            name = "c";
            port = 22;
          }
        ];
    # Dedup doesn't skip the check: an element that doesn't fit still fails.
    test-typed-two-routes-bad-element-fails = cell {
      policies = {
        p = bare;
        r = bare;
      };
      qType = portType;
      tuxQ = [ { port = 1; } ];
      sorted = false;
      expectedError = {
        type = "ThrownError";
        msg = "den\\.attributes\\.q\\..*\\.name.*has no value defined";
      };
    } null;
    test-typed-config-dependent-two-routes-bad-element-fails = cell {
      policies = {
        p = bare;
        r = bare;
      };
      qType = portType;
      tuxQ = { config, ... }: [ { port = 1; } ];
      sorted = false;
      expectedError = {
        type = "ThrownError";
        msg = "den\\.attributes\\.q\\..*\\.name.*has no value defined";
      };
    } null;
    # Two filter-only hops: each element keeps its position from before the
    # first filter, so the pet's two overlapping routes don't collide after the
    # user's filter, and every selected element arrives once.
    test-typed-two-filter-hops-overlapping-routes = twoHopCell { } ports;
    test-typed-config-dependent-two-filter-hops-overlapping-routes = twoHopCell { } (
      { config, ... }: ports
    );
    # A transform at the second hop makes new results: each route's copy
    # delivers, so the shared element arrives twice, as a transform always has.
    test-typed-config-dependent-transform-hop-delivers-each = twoHopCell {
      userStages = pipe: [
        (pipe.transform (v: v // { name = "${v.name}!"; }))
        pipe.expose
      ];
      expected = [
        "a!"
        "b!"
        "b!"
        "c!"
      ];
    } ({ config, ... }: ports);
  };
}
