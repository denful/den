{ inputs, lib, ... }:
let
  evaluate =
    deps: modules:
    (lib.evalModules {
      specialArgs.inputs = deps;
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  plain = evaluate { inherit (inputs) den nixpkgs; };
  host = cfg: name: cfg.flake.nixosConfigurations.${name}.config;
  entries =
    modules: file: builtins.fromJSON (host (plain modules) "igloo").environment.etc.${file}.text;
  exposure =
    { den, lib, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.attributes.editors.description = "Editor names for the host inventory";

      den.aspects.igloo = {
        editors = "vim";
        nixos =
          { editors, ... }:
          {
            environment.etc."editors.json".text = builtins.toJSON (lib.sort builtins.lessThan editors);
          };
      };

      den.aspects.tux.editors = [
        {
          name = "vim";
          share = true;
        }
        {
          name = "nano";
          share = false;
        }
      ];
      den.policies.share-editors =
        { user, ... }:
        [
          (pipe.from "editors" [
            (pipe.filter (editor: editor.share))
            (pipe.transform (editor: editor.name))
            pipe.expose
          ])
        ];
      den.aspects.tux.includes = [ den.policies.share-editors ];
    };
  collection =
    { den, lib, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.hosts.x86_64-linux.iceberg = { };
      den.hosts.aarch64-linux.floe = { };
      den.attributes.backendPorts.description = "Ports offered by backend hosts";

      den.aspects.igloo.backendPorts = 8080;
      den.aspects.iceberg.backendPorts = [
        80
        9090
      ];
      den.aspects.floe.backendPorts = 443;
      den.aspects.tux.backendPorts = 22;

      den.policies.collect-backends =
        { host, ... }:
        [
          (pipe.from "backendPorts" [
            (pipe.collect ({ host, ... }: true))
            (pipe.filter (port: port != 9090))
            pipe.withProvenance
          ])
        ];
      den.aspects.igloo.includes = [ den.policies.collect-backends ];
      den.aspects.igloo.nixos =
        { backendPorts, ... }:
        {
          environment.etc."backends.json".text = builtins.toJSON (
            lib.sort builtins.lessThan (
              map (entry: "${entry.source.host.name}:${toString entry.value}") backendPorts
            )
          );
        };
    };
  broadcast =
    isSyncHub:
    { den, lib, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.includes = [ den.batteries.define-user ];
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";
      den.schema.user.classes = [ "homeManager" ];
      den.schema.host.options.isSyncHub = lib.mkEnableOption "advertise this host as a sync hub";

      den.hosts.x86_64-linux.igloo = {
        inherit isSyncHub;
        users = {
          tux = { };
          alice = { };
        };
      };
      den.hosts.aarch64-linux.floe.users.tux = { };
      den.attributes.devices.description = "Device names by user";
      den.attributes.hubs.description = "Addresses advertised by sync hubs";

      den.aspects."tux@igloo".devices = "laptop";
      den.aspects."tux@floe".devices = "tablet";
      den.aspects.alice.devices = "workstation";
      den.aspects.igloo.hubs = "10.0.0.1";

      den.policies.broadcast-devices =
        { user, ... }:
        let
          sender = user.name;
        in
        [
          (pipe.from "devices" [
            (pipe.broadcast ({ user, ... }: user.name == sender))
          ])
        ];
      den.policies.broadcast-hub =
        { host, ... }:
        lib.optionals (host.isSyncHub or false) [
          (pipe.from "hubs" [ (pipe.broadcast ({ user, ... }: true)) ])
        ];

      den.schema.host.includes = [ den.policies.broadcast-hub ];
      den.schema.user.includes = [
        den.policies.broadcast-devices
        den.aspects.peer-inventory
      ];
      den.aspects.peer-inventory.homeManager =
        { devices, hubs, ... }:
        {
          home.file."peer-inventory.json".text = builtins.toJSON {
            devices = lib.sort builtins.lessThan devices;
            inherit hubs;
          };
        };
    };
  collector =
    predicate:
    { den, ... }:
    {
      den.policies.collect-backends = lib.mkForce (
        { host, ... }:
        let
          inherit (den.lib.policy) pipe;
        in
        [
          (pipe.from "backendPorts" [
            (pipe.collectAll predicate)
            (pipe.filter (port: port != 9090))
            pipe.withProvenance
          ])
        ]
      );
    };
  inventories =
    isSyncHub:
    let
      cfg = evaluate { inherit (inputs) den nixpkgs home-manager; } [ (broadcast isSyncHub) ];
    in
    lib.genAttrs [ "igloo" "floe" ] (
      name:
      lib.mapAttrs (_: hm: builtins.fromJSON hm.home.file."peer-inventory.json".text)
        (host cfg name).home-manager.users
    );
  roster = hubs: {
    igloo = {
      tux = {
        devices = [
          "laptop"
          "tablet"
        ];
        inherit hubs;
      };
      alice = {
        devices = [ "workstation" ];
        inherit hubs;
      };
    };
    floe.tux = {
      devices = [
        "laptop"
        "tablet"
      ];
      inherit hubs;
    };
  };
  # "Collect with provenance": who can pull user values. Hosts igloo (users
  # tux, pingu) and iceberg (user carol); each user emits one port.
  userPorts =
    { den, lib, ... }:
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo.users = {
        tux = { };
        pingu = { };
      };
      den.hosts.x86_64-linux.iceberg.users.carol = { };
      den.attributes.userPorts.description = "Ports users serve";
      den.aspects.tux.userPorts = 22;
      den.aspects.pingu.userPorts = 2222;
      den.aspects.carol.userPorts = 8022;
    };
  # The host pulls with the given stage and lists "user:port" for entries
  # that came from a user scope.
  hostPull =
    stage:
    { den, lib, ... }:
    {
      den.policies.pull-user-ports =
        { host, ... }:
        [
          (den.lib.policy.pipe.from "userPorts" [
            (stage den.lib.policy.pipe host)
            den.lib.policy.pipe.withProvenance
          ])
        ];
      den.aspects.igloo.includes = [ den.policies.pull-user-ports ];
      den.aspects.igloo.nixos =
        { userPorts, ... }:
        {
          environment.etc."user-ports.json".text = builtins.toJSON (
            lib.sort builtins.lessThan (
              map (e: "${e.source.user.name}:${toString e.value}") (
                builtins.filter (e: e.source ? user) userPorts
              )
            )
          );
        };
    };
  # Each user exposes its values with provenance (stages given), and igloo
  # lists "user:port" from each entry's source.
  userExpose =
    stages:
    { den, lib, ... }:
    {
      den.policies.share-user-ports =
        { user, ... }:
        [
          (den.lib.policy.pipe.from "userPorts" (stages den.lib.policy.pipe))
        ];
      den.schema.user.includes = [ den.policies.share-user-ports ];
      # The receiving pipe decides the shape: with withProvenance here, every
      # entry is { value; source; }.
      den.policies.read-user-ports =
        { host, ... }:
        [
          (den.lib.policy.pipe.from "userPorts" [ den.lib.policy.pipe.withProvenance ])
        ];
      den.aspects.igloo.includes = [ den.policies.read-user-ports ];
      den.aspects.igloo.nixos =
        { userPorts, ... }:
        {
          environment.etc."user-ports.json".text = builtins.toJSON (
            lib.sort builtins.lessThan (
              map (
                e:
                "${
                  if e.source ? pet then
                    "pet:${e.source.pet.name}"
                  else
                    e.source.user.name or "host:${e.source.host.name}"
                }:${toString e.value}"
              ) userPorts
            )
          );
        };
    };
  # A user pulls from its sibling users with collect.
  userPull =
    { den, lib, ... }:
    {
      den.policies.pull-sibling-ports =
        { user, ... }:
        [
          (den.lib.policy.pipe.from "userPorts" [
            (den.lib.policy.pipe.collect ({ user, ... }: true))
            den.lib.policy.pipe.withProvenance
          ])
        ];
      den.aspects.tux.includes = [ den.policies.pull-sibling-ports ];
      den.aspects.tux.user =
        { userPorts, ... }:
        {
          description = builtins.toJSON (
            # A user description may not contain colons.
            lib.sort builtins.lessThan (
              map (e: "${e.source.user.name or "local"}=${toString e.value}") userPorts
            )
          );
        };
    };
  # "An exposed value arrives once per origin": tux exposes `userPorts`
  # through each pipe in `pipes` (one policy each); igloo lists what arrives.
  delivered =
    {
      values ? [ 22 ],
      pipes,
      inline ? null,
    }:
    entries [
      (
        { den, lib, ... }:
        {
          den.default.nixos.system.stateVersion = "25.11";
          den.hosts.x86_64-linux.igloo.users.tux = { };
          den.attributes.userPorts.description = "Ports users serve";
          den.aspects.tux.userPorts = values;
          den.aspects.tux.includes = lib.optional (inline != null) { userPorts = inline; };
          den.policies = lib.listToAttrs (
            lib.imap0 (i: stages: {
              name = "share-${toString i}";
              value =
                { user, ... }:
                [
                  (den.lib.policy.pipe.from "userPorts" (
                    stages den.lib.policy.pipe ++ [ den.lib.policy.pipe.expose ]
                  ))
                ];
            }) pipes
          );
          den.schema.user.includes = lib.imap0 (i: _: den.policies."share-${toString i}") pipes;
          den.aspects.igloo.nixos =
            { userPorts, ... }:
            {
              environment.etc."once.json".text = builtins.toJSON (lib.sort builtins.lessThan userPorts);
            };
        }
      )
    ] "once.json";
  # "Which scopes a predicate matches": igloo (user tux) and iceberg emit
  # ports igloo 1, iceberg 2, tux 3. `collectOn` collects on igloo (whose own 1
  # is always there); `collectOnIceberg` does so on iceberg while tux exposes
  # to igloo.
  predicateSetup =
    {
      collector,
      stages,
      tuxExposes ? false,
    }:
    builtins.fromJSON
      (lib.evalModules {
        specialArgs.inputs = { inherit (inputs) den nixpkgs; };
        modules = [
          inputs.den.flakeModule
          (
            { den, lib, ... }:
            {
              den.default.nixos.system.stateVersion = "25.11";
              den.hosts.x86_64-linux.igloo.users.tux = { };
              den.hosts.x86_64-linux.iceberg = { };
              den.attributes.ports.description = "Ports";
              den.aspects.igloo.ports = 1;
              den.aspects.iceberg.ports = 2;
              den.aspects.tux.ports = 3;
              den.policies.share =
                { user, ... }:
                [
                  (den.lib.policy.pipe.from "ports" [ den.lib.policy.pipe.expose ])
                ];
              den.schema.user.includes = lib.optional tuxExposes den.policies.share;
              den.policies.pull =
                { host, ... }:
                [
                  (den.lib.policy.pipe.from "ports" (stages den.lib.policy.pipe))
                ];
            }
          )
          (
            { den, lib, ... }:
            {
              den.aspects.${collector} = {
                includes = [ den.policies.pull ];
                nixos =
                  { ports, ... }:
                  {
                    environment.etc."ports.json".text = builtins.toJSON (lib.sort builtins.lessThan ports);
                  };
              };
            }
          )
        ];
      }).config.flake.nixosConfigurations.${collector}.config.environment.etc."ports.json".text;
  collectOn =
    stages:
    predicateSetup {
      collector = "igloo";
      inherit stages;
    };
  # igloo broadcasts its 1 with `stages`; iceberg (a host) and alice (a user
  # on iceberg) report what they receive.
  broadcastWith =
    stages:
    let
      ice =
        (lib.evalModules {
          specialArgs.inputs = { inherit (inputs) den nixpkgs; };
          modules = [
            inputs.den.flakeModule
            (
              { den, lib, ... }:
              {
                den.default.nixos.system.stateVersion = "25.11";
                den.hosts.x86_64-linux.igloo = { };
                den.hosts.x86_64-linux.iceberg.users.alice = { };
                den.attributes.ports.description = "Ports";
                den.aspects.igloo.ports = 1;
                den.policies.send =
                  { host, ... }:
                  lib.optional (host.name == "igloo") (den.lib.policy.pipe.from "ports" (stages den.lib.policy.pipe));
                den.schema.host.includes = [ den.policies.send ];
                den.aspects.iceberg.nixos =
                  { ports, ... }:
                  {
                    environment.etc."ports.json".text = builtins.toJSON ports;
                  };
                den.aspects.alice.user =
                  { ports, ... }:
                  {
                    description = builtins.toJSON ports;
                  };
              }
            )
          ];
        }).config.flake.nixosConfigurations.iceberg.config;
    in
    {
      host = builtins.fromJSON ice.environment.etc."ports.json".text;
      user = builtins.fromJSON ice.users.users.alice.description;
    };
  # A kind used only with `resolve.to`: a fleet resolves and instantiates
  # igloo and iceberg and emits "from-fleet"; iceberg emits "from-iceberg".
  # igloo collects with `pred` and reports what it got.
  fleetCollect =
    pred:
    (host (plain [
      (
        { den, lib, ... }:
        let
          inherit (den.lib.policy) pipe resolve instantiate;
        in
        {
          den.default.nixos.system.stateVersion = "25.11";
          den.hosts.x86_64-linux.igloo = { };
          den.hosts.x86_64-linux.iceberg = { };
          den.attributes.q.description = "Probe";
          den.policies.to-fleet = _: [ (resolve.to "fleet" { fleet.name = "fleet"; }) ];
          den.policies.fleet-hosts =
            { fleet, ... }:
            lib.concatMap
              (
                n:
                let
                  h = den.hosts.x86_64-linux.${n};
                in
                [
                  (resolve.to "host" { host = h; })
                  (instantiate h)
                ]
              )
              [
                "igloo"
                "iceberg"
              ];
          den.aspects.fleet-values.q = [ "from-fleet" ];
          den.schema.flake.includes = [ den.policies.to-fleet ];
          den.schema.fleet.includes = [
            den.policies.fleet-hosts
            den.aspects.fleet-values
          ];
          # The fleet instantiates the hosts, so skip the default outputs.
          den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
          den.aspects.iceberg.q = [ "from-iceberg" ];
          den.policies.pull = { host, ... }: [ (pipe.from "q" [ (pipe.collectAll pred) ]) ];
          den.aspects.igloo = {
            includes = [ den.policies.pull ];
            nixos =
              { q, ... }:
              {
                environment.etc."q.json".text = builtins.toJSON q;
              };
          };
        }
      )
    ]) "igloo").environment.etc."q.json".text;
in
{
  flake.tests.docs-cross-scope-pipes = {
    # Any kind counts, even one used only with `resolve.to`: a required
    # `fleet` reaches the fleet (not the hosts, which only inherit it); an
    # optional one selects nothing.
    test-predicate-fleet-kind = {
      expr = {
        required = builtins.fromJSON (fleetCollect ({ fleet, ... }: true));
        optional = builtins.fromJSON (
          fleetCollect (
            {
              fleet ? null,
              ...
            }:
            true
          )
        );
      };
      expected = {
        required = [ "from-fleet" ];
        optional = [ ];
      };
    };
    # Only a required argument naming the scope's own kind selects scopes.
    test-predicate-required-kind = {
      expr = {
        required = collectOn (pipe: [ (pipe.collectAll ({ host, ... }: true)) ]);
        optional = collectOn (pipe: [
          (pipe.collectAll (
            {
              host ? null,
              ...
            }:
            true
          ))
        ]);
      };
      expected = {
        required = [
          1
          2
        ];
        optional = [ 1 ];
      };
    };
    # Optional args after a required kind are context: user is null on hosts.
    test-predicate-optional-after-kind = {
      expr = collectOn (pipe: [
        (pipe.collectAll (
          {
            host,
            user ? null,
            ...
          }:
          user == null
        ))
      ]);
      expected = [
        1
        2
      ];
    };
    # A predicate that names no kind matches no entity scope.
    test-predicate-no-kind = {
      expr = map collectOn [
        (pipe: [ (pipe.collectAll (_: true)) ])
        (pipe: [ (pipe.collectAll ({ ... }: true)) ])
      ];
      expected = [
        [ 1 ]
        [ 1 ]
      ];
    };
    # One stage per kind appends; overlapping matches can deliver a value
    # twice (tux's exposed copy in igloo's pool, plus tux's own).
    test-predicate-two-kinds = {
      expr = {
        union = collectOn (pipe: [
          (pipe.collectAll ({ host, ... }: true))
          (pipe.collectAll ({ user, ... }: true))
        ]);
        overlap = predicateSetup {
          collector = "iceberg";
          tuxExposes = true;
          stages = pipe: [
            (pipe.collectAll ({ host, ... }: true))
            (pipe.collectAll ({ user, ... }: true))
          ];
        };
      };
      expected = {
        union = [
          1
          2
          3
        ];
        overlap = [
          1
          2
          3
          3
        ];
      };
    };
    # Only the first broadcast stage in a pipe is used.
    test-broadcast-first-stage-only = {
      expr = {
        toHost = broadcastWith (pipe: [ (pipe.broadcast ({ host, ... }: true)) ]);
        toUser = broadcastWith (pipe: [ (pipe.broadcast ({ user, ... }: true)) ]);
        hostThenUser = broadcastWith (pipe: [
          (pipe.broadcast ({ host, ... }: true))
          (pipe.broadcast ({ user, ... }: true))
        ]);
        userThenHost = broadcastWith (pipe: [
          (pipe.broadcast ({ user, ... }: true))
          (pipe.broadcast ({ host, ... }: true))
        ]);
      };
      expected =
        let
          hostOnly = {
            host = [ 1 ];
            user = [ ];
          };
          userOnly = {
            host = [ ];
            user = [ 1 ];
          };
        in
        {
          toHost = hostOnly;
          toUser = userOnly;
          hostThenUser = hostOnly;
          userThenHost = userOnly;
        };
    };
    # An unchanged exposed value arrives once per origin, however many pipes
    # expose it. filter keeps origins; transform, fold and append make new
    # results that always arrive; an anonymous inline aspect has no origin.
    # Needs den's once-per-origin fix (#879).
    test-exposed-once-per-origin = {
      expr = {
        once = delivered { pipes = [ (_: [ ]) ]; };
        twice = delivered {
          pipes = [
            (_: [ ])
            (_: [ ])
          ];
        };
        filters = delivered {
          values = [
            5
            22
            8080
          ];
          pipes = [
            (pipe: [ (pipe.filter (n: n < 100)) ])
            (pipe: [ (pipe.filter (n: n > 10)) ])
          ];
        };
        equalElements = delivered {
          values = [
            22
            22
          ];
          pipes = [
            (_: [ ])
            (_: [ ])
          ];
        };
        transforms = delivered {
          pipes = [
            (pipe: [ (pipe.transform (n: n + 1)) ])
            (pipe: [ (pipe.transform (n: n + 1)) ])
          ];
        };
        folds = delivered {
          values = [
            1
            2
          ];
          pipes = [
            (pipe: [ (pipe.fold (acc: n: acc + n) 0) ])
            (pipe: [ (pipe.fold (acc: n: acc + n) 0) ])
          ];
        };
        appends = delivered {
          pipes = [
            (pipe: [ (pipe.append 99) ])
            (pipe: [ (pipe.append 99) ])
          ];
        };
        # One pipe.for per scope: beside a plain expose, its result still
        # arrives.
        forBesidePlain = delivered {
          pipes = [
            (_: [ ])
            (pipe: [ (pipe.for (values: values)) ])
          ];
        };
        anonymous = delivered {
          inline = [ 7 ];
          pipes = [
            (_: [ ])
            (_: [ ])
          ];
        };
      };
      expected = {
        once = [ 22 ];
        twice = [ 22 ];
        filters = [
          5
          22
          8080
        ];
        equalElements = [
          22
          22
        ];
        transforms = [
          23
          23
        ];
        folds = [
          3
          3
        ];
        appends = [
          22
          22
          99
          99
        ];
        anonymous = [
          7
          7
          22
        ];
        forBesidePlain = [
          22
          22
        ];
      };
    };

    # From a host, collect finds no user scopes (they are children, not
    # siblings); collectAll narrowed to this host's users finds them.
    test-host-pulls-user-values = {
      expr = {
        collect = entries [
          userPorts
          (hostPull (pipe: _: pipe.collect ({ user, ... }: true)))
        ] "user-ports.json";
        collectAll = entries [
          userPorts
          (hostPull (pipe: receiver: pipe.collectAll ({ user, host, ... }: host.name == receiver.name)))
        ] "user-ports.json";
      };
      expected = {
        collect = [ ];
        collectAll = [
          "pingu:2222"
          "tux:22"
        ];
      };
    };
    # The host's own value, read through the same receiving pipe, has the
    # host as its source. Needs den's expose-provenance fix.
    test-host-own-value-has-host-source = {
      expr = entries [
        userPorts
        { den.aspects.igloo.userPorts = 80; }
        (userExpose (pipe: [ pipe.expose ]))
      ] "user-ports.json";
      expected = [
        "host:igloo:80"
        "pingu:2222"
        "tux:22"
      ];
    };
    # The host's receiving withProvenance gives exposed values the exposing
    # user as their source; the user pipe has no withProvenance. Needs den's
    # expose-provenance fix.
    test-host-reads-exposed-provenance = {
      expr = entries [
        userPorts
        (userExpose (pipe: [ pipe.expose ]))
      ] "user-ports.json";
      expected = [
        "pingu:2222"
        "tux:22"
      ];
    };
    # Two levels: a pet entity under tux exposes to tux, and tux exposes to
    # igloo; the pet's value keeps the pet's scope as its source. Needs den's
    # expose-provenance fix.
    test-relayed-value-keeps-first-source = {
      expr = entries [
        userPorts
        (userExpose (pipe: [ pipe.expose ]))
        (
          { den, lib, ... }:
          {
            den.schema.pet = {
              isEntity = true;
              parent = "user";
            };
            den.policies.tux-pets =
              { user, ... }:
              lib.optional (user.name == "tux") (den.lib.policy.resolve.to "pet" { pet.name = "rex"; });
            den.policies.pet-share =
              { pet, ... }:
              [
                (den.lib.policy.pipe.from "userPorts" [ den.lib.policy.pipe.expose ])
              ];
            den.aspects.pet-port =
              { pet, ... }:
              {
                userPorts = 9999;
              };
            den.schema.user.includes = [ den.policies.tux-pets ];
            den.schema.pet.includes = [
              den.policies.pet-share
              den.aspects.pet-port
            ];
          }
        )
      ] "user-ports.json";
      expected = [
        "pet:rex:9999"
        "pingu:2222"
        "tux:22"
      ];
    };
    # Relayed through tux, the pet's value keeps the pet as its source,
    # whether either value is config-dependent, and through a transform or a
    # filter at tux (the filter drops tux's own 22). A fold at tux makes its
    # one result tux's. Each user runs the same
    # stages before expose. Needs den's expose-provenance fix.
    test-relayed-value-source-through-middle-stages = {
      expr =
        map
          (
            {
              petPort,
              tuxOwn,
              stages ? (_: [ ]),
            }:
            entries [
              userPorts
              (userExpose (pipe: stages pipe ++ [ pipe.expose ]))
              { den.aspects.tux.userPorts = lib.mkForce tuxOwn; }
              (
                { den, lib, ... }:
                {
                  den.schema.pet = {
                    isEntity = true;
                    parent = "user";
                  };
                  den.policies.tux-pets =
                    { user, ... }:
                    lib.optional (user.name == "tux") (den.lib.policy.resolve.to "pet" { pet.name = "rex"; });
                  den.policies.pet-share =
                    { pet, ... }:
                    [
                      (den.lib.policy.pipe.from "userPorts" [ den.lib.policy.pipe.expose ])
                    ];
                  den.aspects.pet-port =
                    { pet, ... }:
                    {
                      userPorts = petPort;
                    };
                  den.schema.user.includes = [ den.policies.tux-pets ];
                  den.schema.pet.includes = [
                    den.policies.pet-share
                    den.aspects.pet-port
                  ];
                }
              )
            ] "user-ports.json"
          )
          [
            {
              petPort = 9999;
              tuxOwn = { config, ... }: 22;
            }
            {
              petPort = { config, ... }: 9999;
              tuxOwn = 22;
            }
            {
              petPort = 9999;
              tuxOwn = 22;
              stages = pipe: [ (pipe.transform (n: n + 1)) ];
            }
            {
              petPort = 9999;
              tuxOwn = 22;
              stages = pipe: [ (pipe.filter (n: n != 22)) ];
            }
            {
              petPort = 9999;
              tuxOwn = 22;
              stages = pipe: [ (pipe.fold (acc: n: acc + n) 0) ];
            }
          ];
      expected = [
        [
          "pet:rex:9999"
          "pingu:2222"
          "tux:22"
        ]
        [
          "pet:rex:9999"
          "pingu:2222"
          "tux:22"
        ]
        [
          "pet:rex:10000"
          "pingu:2223"
          "tux:23"
        ]
        [
          "pet:rex:9999"
          "pingu:2222"
        ]
        [
          "pingu:2222"
          "tux:10021"
        ]
      ];
    };
    # collect (or collectAll) inside an exposing pipe is an error. Needs den's
    # expose-provenance fix. The control is the same pipe without the collect stage,
    # forced through the same consumer.
    test-collect-inside-expose-throws = {
      expr =
        map
          (
            stages:
            !(builtins.tryEval (
              builtins.deepSeq (entries [
                userPorts
                (userExpose stages)
              ] "user-ports.json") true
            )).success
          )
          [
            (pipe: [
              (pipe.collect ({ user, ... }: true))
              pipe.expose
            ])
            (pipe: [
              (pipe.collectAll ({ user, ... }: true))
              pipe.expose
            ])
            (pipe: [ pipe.expose ])
          ];
      expected = [
        true
        true
        false
      ];
    };
    # A user collects from its sibling users with { user, ... }: true: tux
    # gets pingu's port beside its own, and not carol's on another host.
    test-user-collects-from-sibling-users = {
      expr =
        builtins.fromJSON
          (host (plain [
            userPorts
            userPull
          ]) "igloo").users.users.tux.description;
      expected = [
        "pingu=2222"
        "tux=22"
      ];
    };

    test-expose-retains-both-contributions = {
      expr = entries [ exposure ] "editors.json";
      expected = [
        "vim"
        "vim"
      ];
    };
    test-child-data-stays-local = {
      expr = entries [
        exposure
        { den.aspects.tux.includes = lib.mkForce [ ]; }
      ] "editors.json";
      expected = [ "vim" ];
    };
    test-collect-from-siblings = {
      expr = entries [ collection ] "backends.json";
      expected = [
        "iceberg:80"
        "igloo:8080"
      ];
    };
    test-collect-all-and-restrict-sources = {
      expr = map (predicate: entries [ collection (collector predicate) ] "backends.json") [
        ({ host, ... }: true)
        ({ host, ... }: host.system == "aarch64-linux")
        (_: true)
      ];
      expected = [
        [
          "floe:443"
          "iceberg:80"
          "igloo:8080"
        ]
        [
          "floe:443"
          "igloo:8080"
        ]
        [ "igloo:8080" ]
      ];
    };
    test-per-user-broadcast = {
      expr = inventories true;
      expected = roster [ "10.0.0.1" ];
    };
    test-hub-opt-out = {
      expr = inventories false;
      expected = roster [ ];
    };
  };
}
