# A host's mainModule against its configuration, under an entity kind above hosts.
{ denTest, lib, ... }:
let
  marks =
    etc: builtins.sort (a: b: a < b) (builtins.filter (lib.hasPrefix "mark-") (builtins.attrNames etc));

  base = {
    boot.loader.grub.enable = false;
    fileSystems."/" = {
      device = "/dev/null";
      fsType = "auto";
    };
  };

  # flake-system -> environment prod -> every host, as a fleet topology declares.
  envTopology =
    { den, ... }:
    let
      inherit (den.lib.policy) resolve instantiate;
    in
    {
      den.schema.environment.isEntity = true;
      den.schema.host.parent = "environment";
      den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
      den.policies.test-env-walk =
        { system, ... }:
        [
          (resolve.to "environment" {
            environment = {
              name = "prod";
              aspect = den.aspects.prod-env;
            };
          })
        ];
      den.policies.test-env-to-host =
        { environment, ... }:
        lib.concatMap (
          host:
          lib.optionals (host.intoAttr != [ ]) [
            (resolve.to "host" { inherit host; })
            (instantiate host)
          ]
        ) (builtins.attrValues (den.hosts.x86_64-linux or { }));
      den.schema.flake-system.includes = [ den.policies.test-env-walk ];
      den.schema.environment.includes = [ den.policies.test-env-to-host ];
      den.aspects.prod-env.nixos = { };
    };

  common =
    { den, ... }:
    {
      den.default.homeManager.home.stateVersion = "25.11";
      den.default.includes = [ den._.define-user ];
      den.schema.user.classes = [ "homeManager" ];
      den.default.nixos = base // {
        environment.etc."mark-base".text = "b";
      };
      den.hosts.x86_64-linux.igloo.users.tux = { };
    };

  # Every host resolves under the environment, only placed ones instantiate; `cold` never resolves.
  externalShelf =
    { den, ... }:
    let
      inherit (den.lib.policy) resolve instantiate;
    in
    {
      den.policies.test-env-to-host-no-instantiate =
        { environment, ... }:
        lib.concatMap (
          host:
          [ (resolve.to "host" { inherit host; }) ]
          ++ lib.optionals (host.intoAttr != [ ]) [ (instantiate host) ]
        ) (builtins.filter (h: h.name != "cold") (builtins.attrValues (den.hosts.x86_64-linux or { })));
      den.schema.environment.excludes = [ den.policies.test-env-to-host ];
      den.schema.environment.includes = [ den.policies.test-env-to-host-no-instantiate ];
      den.hosts.x86_64-linux.shelf.intoAttr = [ ];
      den.hosts.x86_64-linux.cold.intoAttr = [ ];
    };

  twoEnvs =
    { den, ... }:
    let
      inherit (den.lib.policy) resolve instantiate;
    in
    {
      den.schema.environment.isEntity = true;
      den.schema.host.parent = "environment";
      den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
      den.policies.test-env-walk =
        { system, ... }:
        map (n: resolve.to "environment" { environment.name = n; }) [
          "a"
          "b"
        ];
      den.policies.test-env-to-hosts =
        { environment, ... }:
        [
          (resolve.to "host" { host = den.hosts.x86_64-linux.shelf; })
          (resolve.to "host" { host = den.hosts.x86_64-linux.mix; })
        ]
        ++ lib.optional (environment.name == "b") (instantiate den.hosts.x86_64-linux.mix);
      den.schema.flake-system.includes = [ den.policies.test-env-walk ];
      den.schema.environment.includes = [ den.policies.test-env-to-hosts ];
      den.hosts.x86_64-linux.igloo.intoAttr = lib.mkForce [ ];
      den.hosts.x86_64-linux.shelf.intoAttr = [ ];
      den.hosts.x86_64-linux.mix = { };
      den.schema.host.includes = [
        (
          { environment, host, ... }:
          {
            nixos.environment.etc."mark-${host.name}".text = environment.name;
          }
        )
      ];
    };

  # Shelf resolved once per tier under the environment, each a distinct walked scope.
  tiers =
    ts:
    { den, ... }:
    {
      den.policies.test-env-to-shelf-tiers =
        { environment, ... }:
        map (
          tier:
          den.lib.policy.resolve.to "host" {
            host = den.hosts.x86_64-linux.shelf;
            inherit tier;
          }
        ) ts;
      den.schema.environment.includes = [ den.policies.test-env-to-shelf-tiers ];
      den.hosts.x86_64-linux.shelf.intoAttr = [ ];
      den.aspects.shelf.nixos =
        { tier, ... }:
        {
          environment.etc."mark-tier".text = tier;
        };
    };

  # One environment per system, walking `hostsOf system`; shelf is unplaced on two systems.
  perSystemEnv =
    hostsOf:
    { den, ... }:
    let
      inherit (den.lib.policy) resolve instantiate;
    in
    {
      den.schema.environment.isEntity = true;
      den.schema.host.parent = "environment";
      den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
      den.policies.test-env-walk =
        { system, ... }: [ (resolve.to "environment" { environment.name = "prod-${system}"; }) ];
      den.policies.test-env-to-hosts =
        { environment, system, ... }:
        lib.concatMap (
          host:
          [ (resolve.to "host" { inherit host; }) ]
          ++ lib.optionals (host.intoAttr != [ ]) [ (instantiate host) ]
        ) (hostsOf system);
      den.schema.flake-system.includes = [ den.policies.test-env-walk ];
      den.schema.environment.includes = [ den.policies.test-env-to-hosts ];
      den.hosts.x86_64-linux.shelf.intoAttr = [ ];
      den.hosts.aarch64-linux.shelf.intoAttr = [ ];
      den.aspects.shelf.nixos =
        { environment, ... }:
        {
          environment.etc."mark-shelf".text = environment.name;
        };
    };

  fromMain =
    h:
    (h.instantiate {
      modules = [
        h.mainModule
        { nixpkgs.hostPlatform = h.system; }
      ];
    }).config;

  # mainModule's markers against the flake's configuration's.
  cell =
    extra:
    denTest (
      { den, igloo, ... }:
      {
        imports = [
          common
          envTopology
          extra
        ];
        expr = marks (fromMain den.hosts.x86_64-linux.igloo).environment.etc;
        expected = marks igloo.environment.etc;
      }
    );
in
{
  flake.tests.mainmodule-ancestor-kind = {

    # A host include that needs the environment's context.
    test-environment-context-include = cell (
      { den, ... }:
      {
        den.aspects.envx.nixos.environment.etc."mark-env".text = "e";
        den.schema.host.includes = [
          (
            { environment, host, ... }:
            {
              includes = [ den.aspects.envx ];
            }
          )
        ];
      }
    );

    # The environment's provides.to-users, with host-class content.
    test-environment-provides-to-users = cell (
      { den, ... }:
      {
        den.aspects.prod-env.provides.to-users.includes = [
          { nixos.environment.etc."mark-to-users".text = "u"; }
        ];
      }
    );

    # The environment kind excludes content the host includes.
    test-environment-exclude = cell (
      { den, ... }:
      {
        den.aspects.dropped.nixos.environment.etc."mark-dropped".text = "d";
        den.aspects.kept.nixos.environment.etc."mark-kept".text = "k";
        den.aspects.igloo.includes = [
          den.aspects.dropped
          den.aspects.kept
        ];
        den.schema.environment.excludes = [ den.aspects.dropped ];
      }
    );

    # The environment's provides.to-users, with home-manager content.
    test-environment-provides-to-users-home-manager = denTest (
      { den, igloo, ... }:
      {
        imports = [
          common
          envTopology
        ];
        den.aspects.prod-env.provides.to-users.includes = [
          { homeManager.home.file."mark-hm".text = "h"; }
        ];
        expr = marks (fromMain den.hosts.x86_64-linux.igloo).home-manager.users.tux.home.file;
        expected = marks igloo.home-manager.users.tux.home.file;
      }
    );

    # A value collected from a sibling host through a pipe.
    test-sibling-pipe-collect = denTest (
      { den, igloo, ... }:
      let
        h = den.hosts.x86_64-linux.igloo;
      in
      {
        imports = [
          common
          envTopology
        ];
        den.hosts.x86_64-linux.iceberg = { };
        den.quirks.addrs.description = "addresses";
        den.policies.collect-addrs =
          { host, ... }:
          [ (den.lib.policy.pipe.from "addrs" [ (den.lib.policy.pipe.collect ({ host, ... }: true)) ]) ];
        den.schema.host.includes = [ den.policies.collect-addrs ];
        den.aspects.iceberg.addrs = "10.0.0.2";
        den.aspects.igloo = {
          addrs = "10.0.0.1";
          nixos =
            { addrs, lib, ... }:
            {
              networking.domain = lib.concatStringsSep "," (lib.sort (a: b: a < b) addrs);
            };
        };
        expr = (fromMain h).networking.domain;
        expected = igloo.networking.domain;
      }
    );

    # Two hosts with the same name on two systems: each mainModule is its own.
    test-same-name-two-systems = denTest (
      { den, config, ... }:
      let
        inherit (den.lib.policy) resolve instantiate;
        cfgOf = n: config.flake.nixosConfigurations.${n}.config;
      in
      {
        imports = [ common ];
        den.schema.environment.isEntity = true;
        den.schema.host.parent = "environment";
        den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
        den.policies.test-env-walk =
          { system, ... }: [ (resolve.to "environment" { environment.name = "prod-${system}"; }) ];
        den.policies.test-env-to-host =
          { environment, system, ... }:
          lib.concatMap (host: [
            (resolve.to "host" { inherit host; })
            (instantiate host)
          ]) (builtins.attrValues (den.hosts.${system} or { }));
        den.schema.flake-system.includes = [ den.policies.test-env-walk ];
        den.schema.environment.includes = [ den.policies.test-env-to-host ];
        den.hosts.aarch64-linux.igloo.intoAttr = [
          "nixosConfigurations"
          "igloo-arm"
        ];
        den.schema.host.includes = [
          (
            { environment, host, ... }:
            {
              nixos.environment.etc."mark-${host.system}".text = environment.name;
            }
          )
        ];
        expr = map (n: marks (fromMain n.h).environment.etc) [
          { h = den.hosts.x86_64-linux.igloo; }
          { h = den.hosts.aarch64-linux.igloo; }
        ];
        expected = [
          (marks (cfgOf "igloo").environment.etc)
          (marks (cfgOf "igloo-arm").environment.etc)
        ];
      }
    );

    # A host the flake doesn't instantiate keeps its host-rooted resolve.
    test-not-instantiated-host = denTest (
      { den, ... }:
      {
        imports = [
          common
          envTopology
        ];
        den.hosts.x86_64-linux.shelf.intoAttr = [ ];
        den.aspects.shelf.nixos.environment.etc."mark-shelf".text = "s";
        expr = marks (fromMain den.hosts.x86_64-linux.shelf).environment.etc;
        expected = [
          "mark-base"
          "mark-shelf"
        ];
      }
    );

    # The same host delivered from two scopes is refused by name.
    test-duplicate-delivery-refused = denTest (
      { den, ... }:
      let
        inherit (den.lib.policy) resolve instantiate;
      in
      {
        imports = [ common ];
        den.schema.environment.isEntity = true;
        den.schema.host.parent = "environment";
        den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
        den.policies.test-env-walk =
          { system, ... }:
          map (n: resolve.to "environment" { environment.name = n; }) [
            "a"
            "b"
          ];
        den.policies.test-env-to-host =
          { environment, ... }:
          [
            (resolve.to "host" { host = den.hosts.x86_64-linux.igloo; })
            (instantiate den.hosts.x86_64-linux.igloo)
          ];
        den.schema.flake-system.includes = [ den.policies.test-env-walk ];
        den.schema.environment.includes = [ den.policies.test-env-to-host ];
        expr = (fromMain den.hosts.x86_64-linux.igloo).environment.etc ? "mark-base";
        expectedError = {
          type = "ThrownError";
          msg = "den: two scopes deliver igloo";
        };
      }
    );

    # No kind above hosts: mainModule stays lazy in its siblings.
    test-no-parent-sibling-include-poison = denTest (
      { den, ... }:
      {
        imports = [ common ];
        den.hosts.x86_64-linux.iceberg = { };
        den.aspects.iceberg.includes = [ (_: throw "den-test: sibling include forced") ];
        expr = marks (fromMain den.hosts.x86_64-linux.igloo).environment.etc;
        expected = [ "mark-base" ];
      }
    );
    test-no-parent-sibling-option-poison = denTest (
      { den, ... }:
      {
        imports = [ common ];
        den.hosts.x86_64-linux.iceberg = { };
        den.aspects.iceberg.nixos.environment.etc."poison".text = throw "den-test: sibling option forced";
        expr = marks (fromMain den.hosts.x86_64-linux.igloo).environment.etc;
        expected = [ "mark-base" ];
      }
    );

    # With one: a sibling's include reaches it, as it reaches the configuration; its options don't.
    test-parent-sibling-option-poison = denTest (
      { den, ... }:
      {
        imports = [
          common
          envTopology
        ];
        den.hosts.x86_64-linux.iceberg = { };
        den.aspects.iceberg.nixos.environment.etc."poison".text = throw "den-test: sibling option forced";
        expr = marks (fromMain den.hosts.x86_64-linux.igloo).environment.etc;
        expected = [ "mark-base" ];
      }
    );
    test-parent-sibling-include-poison = denTest (
      { den, ... }:
      {
        imports = [
          common
          envTopology
        ];
        den.hosts.x86_64-linux.iceberg = { };
        den.aspects.iceberg.includes = [ (_: throw "den-test: sibling include forced") ];
        expr = marks (fromMain den.hosts.x86_64-linux.igloo).environment.etc;
        expectedError = {
          type = "ThrownError";
          msg = "den-test: sibling include forced";
        };
      }
    );

    # Binding a peer's mainModule or asking `? imports` in the walk forces nothing.
    test-in-walk-peer-mainmodule-shape = denTest (
      { den, igloo, ... }:
      {
        imports = [
          common
          envTopology
        ];
        den.hosts.x86_64-linux.iceberg = { };
        den.schema.host.includes = [
          (
            { host, ... }:
            lib.optionalAttrs (host.name == "igloo" && den.hosts.x86_64-linux.iceberg.mainModule ? imports) {
              nixos.environment.etc."mark-peer-shape".text = "y";
            }
          )
        ];
        expr = igloo.environment.etc ? "mark-peer-shape";
        expected = true;
      }
    );

    # Directly, since no fixture reaches an empty delivery.
    test-mainmodule-imports-selection = denTest (
      { den, ... }:
      let
        sel = den.lib.aspects.__mainModuleImports;
      in
      {
        expr = [
          (sel {
            gated = true;
            delivered = [ "fleet" ];
            rooted = [ "rooted" ];
          })
          (sel {
            gated = true;
            delivered = null;
            rooted = [ "rooted" ];
          })
          (sel {
            gated = false;
            delivered = [ "fleet" ];
            rooted = [ "rooted" ];
          })
        ];
        expected = [
          [ "fleet" ]
          [ "rooted" ]
          [ "rooted" ]
        ];
      }
    );

    # A host the walk resolves but den doesn't place: its mainModule, evaluated
    # outside den, carries the environment's context; den builds no output for it.
    test-resolved-unplaced-host = denTest (
      { den, config, ... }:
      {
        imports = [
          common
          envTopology
          externalShelf
        ];
        den.aspects.shelf.nixos =
          { environment, host, ... }:
          {
            environment.etc."mark-${host.name}".text = environment.name;
          };
        expr = {
          text = (fromMain den.hosts.x86_64-linux.shelf).environment.etc."mark-shelf".text or null;
          placed = config.flake.nixosConfigurations ? shelf;
        };
        expected = {
          text = "prod";
          placed = false;
        };
      }
    );

    # Resolved twice from the same environment: one walked scope, one delivery.
    test-resolved-unplaced-same-scope-twice = denTest (
      { den, ... }:
      {
        imports = [
          common
          envTopology
          externalShelf
        ];
        den.policies.test-env-to-shelf-again =
          { environment, ... }:
          [ (den.lib.policy.resolve.to "host" { host = den.hosts.x86_64-linux.shelf; }) ];
        den.schema.environment.includes = [ den.policies.test-env-to-shelf-again ];
        den.aspects.shelf.nixos =
          { environment, ... }:
          {
            environment.etc."mark-shelf".text = environment.name;
          };
        expr = (fromMain den.hosts.x86_64-linux.shelf).environment.etc."mark-shelf".text;
        expected = "prod";
      }
    );

    # Two walked scopes of one host under one environment, differing in a
    # non-entity binding, are distinct occurrences; one such scope is not.
    test-resolved-unplaced-two-tiers-refused = denTest (
      { den, ... }:
      {
        imports = [
          common
          envTopology
          (tiers [
            "a"
            "b"
          ])
        ];
        expr = (fromMain den.hosts.x86_64-linux.shelf).environment.etc."mark-tier".text;
        expectedError = {
          type = "ThrownError";
          msg = "den: two scopes deliver shelf";
        };
      }
    );
    test-resolved-unplaced-one-tier = denTest (
      { den, ... }:
      {
        imports = [
          common
          envTopology
          (tiers [ "a" ])
        ];
        expr = (fromMain den.hosts.x86_64-linux.shelf).environment.etc."mark-tier".text;
        expected = "a";
      }
    );

    # Walked under an intermediate kind (environment -> rack -> host), not
    # directly under the parent kind: the host-rooted resolve, without the environment.
    test-resolved-under-intermediate-kind = denTest (
      { den, ... }:
      let
        inherit (den.lib.policy) resolve;
      in
      {
        imports = [ common ];
        den.schema.environment.isEntity = true;
        den.schema.rack.isEntity = true;
        den.schema.host.parent = "environment";
        den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
        den.policies.test-env-walk =
          { system, ... }: [ (resolve.to "environment" { environment.name = "prod"; }) ];
        den.policies.test-env-to-rack = { environment, ... }: [ (resolve.to "rack" { rack.name = "r1"; }) ];
        den.policies.test-rack-to-host =
          { rack, ... }: [ (resolve.to "host" { host = den.hosts.x86_64-linux.shelf; }) ];
        den.schema.flake-system.includes = [ den.policies.test-env-walk ];
        den.schema.environment.includes = [ den.policies.test-env-to-rack ];
        den.schema.rack.includes = [ den.policies.test-rack-to-host ];
        den.hosts.x86_64-linux.shelf.intoAttr = [ ];
        den.aspects.shelf.nixos =
          { environment, ... }:
          {
            environment.etc."mark-shelf".text = environment.name;
          };
        expr = (fromMain den.hosts.x86_64-linux.shelf).environment.etc ? "mark-shelf";
        expected = false;
      }
    );

    # An environment resolved once per system: same-named unplaced hosts on two
    # systems, each walked only in its own system's copy, don't collide.
    test-resolved-unplaced-per-system = denTest (
      { den, ... }:
      {
        imports = [
          common
          (perSystemEnv (system: builtins.attrValues (den.hosts.${system} or { })))
        ];
        expr = map (h: (fromMain h).environment.etc."mark-shelf".text) [
          den.hosts.x86_64-linux.shelf
          den.hosts.aarch64-linux.shelf
        ];
        expected = [
          "prod-x86_64-linux"
          "prod-aarch64-linux"
        ];
      }
    );
    # One unplaced host walked in both copies is ambiguous, and refused by name.
    test-resolved-unplaced-repeated-walk-refused = denTest (
      { den, ... }:
      {
        imports = [
          common
          (perSystemEnv (_: [ den.hosts.x86_64-linux.shelf ]))
        ];
        expr = (fromMain den.hosts.x86_64-linux.shelf).environment.etc."mark-shelf".text;
        expectedError = {
          type = "ThrownError";
          msg = "den: two scopes deliver shelf";
        };
      }
    );

    # An unplaced darwin host's delivery is keyed by its own class.
    test-resolved-unplaced-darwin-key = denTest (
      { den, ... }:
      let
        inherit (den.lib.policy) resolve;
        mac = den.hosts.aarch64-darwin.mac;
      in
      {
        imports = [ common ];
        den.schema.environment.isEntity = true;
        den.schema.host.parent = "environment";
        den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
        den.policies.test-env-walk =
          { system, ... }: [ (resolve.to "environment" { environment.name = "prod"; }) ];
        den.policies.test-env-to-mac =
          { environment, system, ... }:
          lib.optional (system == "aarch64-darwin") (resolve.to "host" { host = mac; });
        den.schema.flake-system.includes = [ den.policies.test-env-walk ];
        den.schema.environment.includes = [ den.policies.test-env-to-mac ];
        den.hosts.aarch64-darwin.mac.intoAttr = [ ];
        den.aspects.mac.darwin =
          { environment, ... }:
          {
            system.defaults.dock.autohide = true;
          };
        expr = {
          inherit (mac) class;
          delivered = den.__fleet.fleet.delivery ? ${den.lib.aspects.__landingKey mac};
        };
        expected = {
          class = "darwin";
          delivered = true;
        };
      }
    );

    # Controls: a placed sibling under the same policy, and a host the walk never resolves.
    test-resolved-unplaced-sibling-control = denTest (
      { den, igloo, ... }:
      {
        imports = [
          common
          envTopology
          externalShelf
        ];
        den.aspects.igloo.nixos =
          { environment, ... }:
          {
            environment.etc."mark-igloo".text = environment.name;
          };
        expr = (fromMain den.hosts.x86_64-linux.igloo).environment.etc."mark-igloo".text;
        expected = igloo.environment.etc."mark-igloo".text;
      }
    );
    test-unwalked-host-control = denTest (
      { den, ... }:
      {
        imports = [
          common
          envTopology
          externalShelf
        ];
        den.aspects.cold.nixos.environment.etc."mark-cold".text = "c";
        expr = marks (fromMain den.hosts.x86_64-linux.cold).environment.etc;
        expected = [
          "mark-base"
          "mark-cold"
        ];
      }
    );

    # Two environments resolve the same hosts. `mix` is instantiated under `b`
    # only, so its instantiated delivery wins; `shelf`, resolved but unplaced in
    # both, is ambiguous and refused by name when its mainModule is read.
    test-resolved-unplaced-mixed-instantiated-wins = denTest (
      { den, config, ... }:
      {
        imports = [
          common
          twoEnvs
        ];
        expr = (fromMain den.hosts.x86_64-linux.mix).environment.etc."mark-mix".text;
        expected = config.flake.nixosConfigurations.mix.config.environment.etc."mark-mix".text;
      }
    );
    test-resolved-unplaced-duplicate-refused = denTest (
      { den, ... }:
      {
        imports = [
          common
          twoEnvs
        ];
        expr = (fromMain den.hosts.x86_64-linux.shelf).environment.etc."mark-shelf".text;
        expectedError = {
          type = "ThrownError";
          msg = "den: two scopes deliver shelf";
        };
      }
    );
  };
}
