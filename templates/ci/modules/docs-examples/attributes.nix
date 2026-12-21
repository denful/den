# Backs docs/src/content/docs/guides/attributes.mdx.
# Evaluates every printed block on den's real defaults (plain lib.evalModules + inputs.den.flakeModule).
{ inputs, lib, ... }:
let
  evalReal =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;

  iglooOf = modules: (evalReal modules).flake.nixosConfigurations.igloo.config;

  # Block 1: Quick start: firewall ports
  quickstart =
    { den, lib, ... }:
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };
      den.attributes.openPorts.description = "TCP ports to open";

      den.aspects.nginx = {
        nixos.services.nginx.enable = true;
        openPorts = [
          80
          443
        ];
      };

      den.aspects.postgres = {
        nixos.services.postgresql.enable = true;
        openPorts = 5432;
      };

      den.aspects.networking.nixos =
        { openPorts, ... }:
        {
          networking.firewall.allowedTCPPorts = lib.sort builtins.lessThan openPorts;
        };

      den.aspects.igloo.includes = [
        den.aspects.nginx
        den.aspects.postgres
        den.aspects.networking
      ];
    };

  # Block 2: Scoping base module
  scopingBase =
    { den, lib, ... }:
    {
      den.default.includes = [ den.batteries.define-user ];
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";
      den.schema.user.classes = [ "homeManager" ];
      den.hosts.x86_64-linux.igloo.users = {
        tux = { };
        alice = { };
      };
      den.attributes.q.description = "Scoped test values";

      den.aspects.igloo = {
        q = "from-igloo";
        nixos =
          { q, ... }:
          {
            environment.etc.host-q.text = builtins.toJSON (lib.sort builtins.lessThan q);
          };
      };

      den.aspects.tux.homeManager =
        { q, ... }:
        {
          home.sessionVariables.TUX_Q = builtins.toJSON (lib.sort builtins.lessThan q);
        };

      den.aspects.alice.q = "from-alice";
    };

  # Block 3: Partial scoping addition (pipe.expose)
  scopingExpose =
    { den, ... }:
    {
      den.aspects.tux.q = "from-tux";
      den.policies.expose-q =
        { user, ... }: [ (den.lib.policy.pipe.from "q" [ den.lib.policy.pipe.expose ]) ];
      den.schema.user.includes = [ den.policies.expose-q ];
    };

  # Block 4: Partial scoping addition (host-scope bind-q)
  scopingBind =
    { den, ... }:
    {
      den.policies.bind-q = { host, ... }: [ (den.lib.policy.pipe.from "q" [ ]) ];
      den.schema.host.includes = [ den.policies.bind-q ];
    };

  # Block 5: Shape the pool with a pipe policy
  chainedPipe =
    { den, lib, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };
      den.attributes.portRules.description = "Firewall rules";

      den.aspects.web.portRules = [
        {
          port = 80;
          proto = "tcp";
        }
        {
          port = 53;
          proto = "udp";
        }
      ];

      den.aspects.networking.nixos =
        { portRules, ... }:
        {
          networking.firewall.allowedTCPPorts = lib.sort builtins.lessThan portRules;
        };

      den.policies.tcp-ports =
        { host, ... }:
        [
          (pipe.from "portRules" [
            (pipe.filter (r: r.proto == "tcp"))
            (pipe.transform (r: r.port))
            (pipe.append 443)
          ])
        ];

      den.aspects.igloo.includes = [
        den.aspects.web
        den.aspects.networking
        den.policies.tcp-ports
      ];
    };

  # Block 6: Targeted delivery with pipe.to
  targetedSecrets =
    { den, lib, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };
      den.attributes.secrets.description = "Secret file paths";

      den.aspects.shared.secrets = {
        public-note = "untargeted";
      };

      den.aspects.backup.nixos =
        { secrets, ... }:
        {
          environment.etc."backup-secret-path".text = (builtins.head secrets).db-password;
        };

      den.aspects.other.nixos =
        { secrets, ... }:
        {
          environment.etc.other-secrets.text = builtins.toJSON secrets;
        };

      den.policies.backup-secrets =
        { host, ... }:
        [
          (pipe.from "secrets" [
            (pipe.filter (_: false))
            (pipe.append { db-password = "/run/secrets/db-pass"; })
            (pipe.for (vs: [ (lib.mergeAttrsList vs) ]))
            (pipe.to [ den.aspects.backup ])
          ])
        ];

      den.schema.host.includes = [ den.policies.backup-secrets ];
      den.aspects.igloo.includes = [
        den.aspects.shared
        den.aspects.backup
        den.aspects.other
      ];
    };

  # Block 7: Derived quirks with pipe.as
  derivedMonitoring =
    { den, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };
      den.attributes.backends.description = "Backend addresses";
      den.attributes.monitoring-targets.description = "Prometheus scrape targets";

      den.aspects.web.backends = [
        {
          addr = "10.0.0.1";
          port = 80;
        }
        {
          addr = "10.0.0.2";
          port = 443;
        }
      ];

      den.aspects.monitor.nixos =
        { monitoring-targets, ... }:
        {
          services.prometheus.scrapeConfigs = [
            {
              job_name = "backends";
              static_configs = [ { targets = monitoring-targets; } ];
            }
          ];
        };

      den.aspects.raw-reader.nixos =
        { backends, ... }:
        {
          environment.etc.raw-backends.text = builtins.toJSON backends;
        };

      den.policies.backends-to-monitoring =
        { host, ... }:
        [
          (pipe.from "backends" [
            (pipe.transform (b: "${b.addr}:${toString b.port}"))
            (pipe.as "monitoring-targets")
          ])
        ];

      den.schema.host.includes = [ den.policies.backends-to-monitoring ];
      den.aspects.igloo.includes = [
        den.aspects.web
        den.aspects.monitor
        den.aspects.raw-reader
      ];
    };

  # Block 8: Context-parametric producers
  contextParametric =
    { den, lib, ... }:
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.schema.host.options.addr = lib.mkOption {
        type = lib.types.str;
        default = "";
      };
      den.hosts.x86_64-linux.igloo.addr = "10.0.0.10";
      den.attributes.prometheus-targets.description = "Per-host Prometheus targets";

      den.aspects.node-exporter = {
        nixos.services.prometheus.exporters.node.enable = true;
        prometheus-targets =
          { host, ... }:
          {
            hostname = host.name;
            inherit (host) addr;
            port = 9100;
          };
      };

      den.aspects.igloo = {
        includes = [ den.aspects.node-exporter ];
        nixos =
          { prometheus-targets, ... }:
          {
            environment.etc.targets.text = builtins.toJSON prometheus-targets;
          };
      };
    };

  # Block 9: Config-dependent thunk (host-local)
  configThunkHost =
    { den, lib, ... }:
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };
      den.attributes.servicePorts.description = "Firewall port declarations";

      den.aspects.ssh = {
        nixos.services.openssh = {
          enable = true;
          ports = [ 2222 ];
          openFirewall = false;
        };
        servicePorts =
          { config, ... }:
          {
            ports = config.services.openssh.ports;
          };
      };

      den.aspects.networking.nixos =
        { servicePorts, ... }:
        {
          networking.firewall.allowedTCPPorts = lib.concatMap (f: f.ports or [ ]) servicePorts;
        };

      den.aspects.igloo.includes = [
        den.aspects.ssh
        den.aspects.networking
      ];
    };

  # Block 10: Config-dependent thunk (user HM + osConfig exposed to host)
  configThunkUser =
    { den, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";
      den.schema.user.classes = [ "homeManager" ];
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.attributes.dev.description = "User device tags";

      den.policies.expose-dev = { user, ... }: [ (pipe.from "dev" [ pipe.expose ]) ];
      den.schema.user.includes = [ den.policies.expose-dev ];

      den.aspects.tux = {
        includes = [ den.batteries.define-user ];
        dev = { config, osConfig, ... }: [ "${config.home.username}@${osConfig.networking.hostName}" ];
      };

      den.aspects.igloo.nixos =
        { dev, ... }:
        {
          networking.hostName = "igloo";
          environment.etc.user-devs.text = builtins.toJSON dev;
        };
    };
  # "Who includes the aspect decides `config`": the printed sshd aspect and a
  # host collector; `includer` picks who includes it, as in the table.
  includerConfig =
    includer:
    { den, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";
      den.schema.user.classes = [ "homeManager" ];
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.migrations.user-host-content.acknowledged = true;
      den.attributes.persistFiles.description = "Files the host should persist";

      den.aspects.sshd = {
        nixos.services.openssh.enable = true;
        persistFiles = { config, ... }: map (key: key.path) config.services.openssh.hostKeys;
      };

      den.policies.expose-persist = { user, ... }: [ (pipe.from "persistFiles" [ pipe.expose ]) ];

      den.aspects.igloo = {
        nixos =
          { persistFiles, ... }:
          {
            environment.etc.persisted.text = builtins.toJSON persistFiles;
          };
        includes =
          lib.optional (includer == "host") den.aspects.sshd
          ++ lib.optional (includer == "user-aspects") den.batteries.user-aspects;
      };

      den.aspects.tux.includes = [
        den.batteries.define-user
      ]
      ++ lib.optional (includer != "host") den.aspects.sshd
      ++ lib.optional (includer == "exposed") den.policies.expose-persist;
    };
  # The same option name in both classes: an exposed value reads the user's.
  sameOptionName =
    includer:
    { den, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";
      den.schema.user.classes = [ "homeManager" ];
      den.migrations.user-host-content.acknowledged = true;
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.attributes.gitState.description = "Whether git is enabled, as seen by the emitter";

      den.aspects.git-probe = {
        nixos.programs.git.enable = true;
        gitState = { config, ... }: [ config.programs.git.enable ];
      };
      den.policies.expose-git = { user, ... }: [ (pipe.from "gitState" [ pipe.expose ]) ];

      den.aspects.igloo = {
        nixos =
          { config, gitState, ... }:
          {
            environment.etc.git-state.text = builtins.toJSON {
              received = gitState;
              hostHasGit = config.programs.git.enable;
            };
          };
        includes = lib.optional (includer == "host") den.aspects.git-probe;
      };
      den.aspects.tux.includes = [
        den.batteries.define-user
      ]
      ++ lib.optionals (includer == "exposed") [
        den.aspects.git-probe
        den.policies.expose-git
      ];
    };
  sameOptionRow =
    includer: builtins.fromJSON (iglooOf [ (sameOptionName includer) ]).environment.etc.git-state.text;
  includerRow =
    includer:
    let
      cfg = iglooOf [ (includerConfig includer) ];
    in
    {
      sshd = cfg.services.openssh.enable;
      keys = builtins.length (builtins.fromJSON cfg.environment.etc.persisted.text);
    };
  # "Give a quirk a type": the printed type, with tux emitting `value` (as
  # a user value) and igloo's NixOS module reading the pool through `read`.
  typedGuide =
    {
      value,
      read ? lib.id,
    }:
    builtins.fromJSON
      (iglooOf [
        (
          { lib, ... }:
          {
            den.default.nixos.system.stateVersion = "25.11";
            den.hosts.x86_64-linux.igloo.users.tux = { };
            den.attributes.preserveHome = {
              description = "Home paths a user keeps";
              type = lib.types.submodule {
                options.login = lib.mkOption { type = lib.types.str; };
                options.directories = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                };
              };
            };
            den.aspects.tux.preserveHome = value;
          }
        )
        (
          { den, ... }:
          {
            den.policies.share =
              { user, ... }:
              [
                (den.lib.policy.pipe.from "preserveHome" [ den.lib.policy.pipe.expose ])
              ];
            den.schema.user.includes = [ den.policies.share ];
            den.aspects.igloo.nixos =
              { preserveHome, ... }:
              {
                environment.etc."preserve.json".text = builtins.toJSON (map read preserveHome);
              };
          }
        )
      ]).environment.etc."preserve.json".text;

  # "Reading other quirks": the printed module, plus `extra` modules. Reads
  # igloo's /etc/firewall-rules as a list of lines.
  readingQuirks =
    extra:
    lib.splitString "\n"
      (iglooOf (
        [
          (
            { den, lib, ... }:
            {
              den.default.nixos.system.stateVersion = "25.11";
              den.hosts.x86_64-linux.igloo = { };
              den.attributes.ports.description = "Ports to open";
              den.attributes.firewallRules.description = "Firewall rules";

              den.aspects.ssh.ports = [ 22 ];
              den.aspects.web.ports = [
                80
                443
              ];
              den.aspects.firewall.firewallRules = { ports, ... }: map (port: "allow ${toString port}") ports;

              den.aspects.igloo = {
                includes = [
                  den.aspects.ssh
                  den.aspects.web
                  den.aspects.firewall
                ];
                nixos =
                  { firewallRules, ... }:
                  {
                    environment.etc."firewall-rules".text = lib.concatStringsSep "\n" (
                      lib.sort builtins.lessThan firewallRules
                    );
                  };
              };
            }
          )
        ]
        ++ extra
      )).environment.etc."firewall-rules".text;

  # "config is always the producer's config": hosts igloo (user tux, Home
  # Manager) and iceberg, each with the hostname battery. A value reading
  # config resolves with its producer's config when it's collected from
  # another host into a spawned node, and when a user's value is exposed to
  # its host and collected by another host.
  producerConfig =
    {
      spawned ? false,
    }:
    (evalReal [
      (
        { den, lib, ... }:
        let
          inherit (den.lib.policy) pipe;
          pull =
            from:
            { host, ... }:
            [
              (pipe.from "tags" [ (pipe.collectAll ({ host, ... }: host.name == from)) ])
            ];
          show = tags: lib.concatStringsSep "," (lib.sort builtins.lessThan tags);
        in
        {
          den.default.nixos.system.stateVersion = "25.11";
          den.default.homeManager.home.stateVersion = "25.11";
          den.default.includes = [
            den.batteries.define-user
            den.batteries.hostname
          ];
          den.hosts.x86_64-linux.igloo.users.tux.classes = [ "homeManager" ];
          den.hosts.x86_64-linux.iceberg = { };
          den.attributes.tags.description = "Tags";
          den.policies.from-iceberg = pull "iceberg";
          den.policies.from-igloo = pull "igloo";
          imports = [
            (
              if spawned then
                {
                  # igloo collects iceberg's value; igloo's homeManager module,
                  # projected onto tux, reads it.
                  den.aspects.iceberg.tags = { config, ... }: [ "host:${config.networking.hostName}" ];
                  den.aspects.igloo = {
                    includes = [ den.policies.from-iceberg ];
                    homeManager =
                      { tags, ... }:
                      {
                        home.sessionVariables.TAGS = show tags;
                      };
                  };
                  den.aspects.tux.includes = [ den.batteries.host-aspects ];
                }
              else
                {
                  # tux's value goes up to igloo; iceberg collects igloo's pool.
                  den.aspects.igloo.tags = { config, ... }: [ "host:${config.networking.hostName}" ];
                  den.aspects.tux.tags = { config, ... }: [ "user:${config.home.username}" ];
                  den.policies.share =
                    { user, ... }:
                    [
                      (pipe.from "tags" [ pipe.expose ])
                    ];
                  den.schema.user.includes = [ den.policies.share ];
                  den.aspects.iceberg = {
                    includes = [ den.policies.from-igloo ];
                    nixos =
                      { tags, ... }:
                      {
                        environment.etc."tags".text = show tags;
                      };
                  };
                }
            )
          ];
        }
      )
    ]).flake.nixosConfigurations;

  # A host's own config-reading value, read in igloo's homeManager module
  # projected onto tux. `bound` adds a host-level pipe on the quirk.
  spawnedOwn =
    bound:
    (iglooOf [
      (
        { den, lib, ... }:
        {
          den.default.nixos.system.stateVersion = "25.11";
          den.default.homeManager.home.stateVersion = "25.11";
          den.default.includes = [
            den.batteries.define-user
            den.batteries.hostname
          ];
          den.hosts.x86_64-linux.igloo.users.tux.classes = [ "homeManager" ];
          den.attributes.tags.description = "Tags";
          # Reports whose config it reads.
          den.aspects.igloo.tags =
            { config, ... }:
            [
              (if config ? home then "home:${config.home.username}" else "host:${config.networking.hostName}")
            ];
          den.policies.bind-tags =
            { host, ... }:
            [
              (den.lib.policy.pipe.from "tags" [ ])
            ];
          den.aspects.igloo.includes = lib.optional bound den.policies.bind-tags;
          den.aspects.igloo.homeManager =
            { tags, ... }:
            {
              home.sessionVariables.TAGS = lib.concatStringsSep "," tags;
            };
          den.aspects.tux.includes = [ den.batteries.host-aspects ];
        }
      )
    ]).home-manager.users.tux.home.sessionVariables.TAGS;

  # A value passed on past its first parent: iceberg exposes its value to a
  # fleet (a scope with no config of its own), which broadcasts it to igloo.
  # Hostnames come from the hostname battery, so producer and reader differ.
  relayed =
    icebergValue:
    (iglooOf [
      (
        { den, lib, ... }:
        let
          inherit (den.lib.policy) pipe resolve instantiate;
        in
        {
          den.default.nixos.system.stateVersion = "25.11";
          den.default.includes = [ den.batteries.hostname ];
          den.hosts.x86_64-linux.igloo = { };
          den.hosts.x86_64-linux.iceberg = { };
          den.attributes.tags.description = "Tags";
          den.policies.to-fleet = _: [ (resolve.to "fleet" { fleet.name = "fleet"; }) ];
          den.policies.fleet-hosts =
            { fleet, ... }:
            lib.concatMap
              (
                n:
                let
                  host = den.hosts.x86_64-linux.${n};
                in
                [
                  (resolve.to "host" { inherit host; })
                  (instantiate host)
                ]
              )
              [
                "igloo"
                "iceberg"
              ];
          den.policies.to-igloo =
            {
              fleet,
              host ? null,
              ...
            }:
            lib.optional (host == null) (
              pipe.from "tags" [ (pipe.broadcast ({ host, ... }: host.name == "igloo")) ]
            );
          den.policies.share = { host, ... }: [ (pipe.from "tags" [ pipe.expose ]) ];
          den.schema.flake.includes = [ den.policies.to-fleet ];
          den.schema.fleet.includes = [
            den.policies.fleet-hosts
            den.policies.to-igloo
          ];
          # The fleet instantiates the hosts, so skip the default outputs.
          den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
          den.aspects.iceberg = {
            includes = [ den.policies.share ];
            tags = icebergValue;
          };
          den.aspects.igloo.nixos =
            { tags, ... }:
            {
              environment.etc."tags".text = lib.concatStringsSep "," tags;
            };
        }
      )
    ]).environment.etc."tags".text;

in
{
  flake.tests.docs-attributes = {
    # A value relayed through a fleet keeps its producer's config; one that
    # also takes `pkgs` gets `pkgs` from the reader and `config` from the
    # producer.
    test-producer-config-relayed-through-fleet = {
      expr = {
        relayed = relayed ({ config, ... }: [ "host:${config.networking.hostName}" ]);
        readerArgument = relayed (
          { config, pkgs, ... }: [ "${pkgs.hello.pname}@${config.networking.hostName}" ]
        );
      };
      expected = {
        relayed = "host:iceberg";
        readerArgument = "hello@iceberg";
      };
    };
    # Bound at the host, a host's own value read in a spawned node uses the
    # host's config; unbound, host-aspects projects the emission onto the
    # user, which reads the user's config.
    test-producer-config-spawned-own-value = {
      expr = {
        bound = spawnedOwn true;
        unbound = spawnedOwn false;
      };
      expected = {
        bound = "host:igloo";
        unbound = "home:tux";
      };
    };
    # Producer config in a spawned node, and for a user's value exposed to
    # its host and collected by another host.
    test-producer-config-spawned-and-collected = {
      expr = {
        spawned =
          (producerConfig { spawned = true; }).igloo.config.home-manager.users.tux.home.sessionVariables.TAGS;
        collected = (producerConfig { }).iceberg.config.environment.etc."tags".text;
      };
      expected = {
        spawned = "host:iceberg";
        collected = "host:igloo,user:tux";
      };
    };
    # A value takes another quirk by name.
    test-reading-other-quirks = {
      expr = readingQuirks [ ];
      expected = [
        "allow 22"
        "allow 443"
        "allow 80"
      ];
    };
    # It sees what children exposed to the emitting scope, after that scope's
    # pipe stages, and can take config too.
    test-reading-other-quirks-scope-view = {
      expr = {
        exposed = readingQuirks [
          (
            { den, ... }:
            {
              den.hosts.x86_64-linux.igloo.users.tux = { };
              den.aspects.tux.ports = [ 2222 ];
              den.policies.share =
                { user, ... }:
                [
                  (den.lib.policy.pipe.from "ports" [ den.lib.policy.pipe.expose ])
                ];
              den.schema.user.includes = [ den.policies.share ];
            }
          )
        ];
        staged = readingQuirks [
          (
            { den, ... }:
            {
              den.policies.only-web =
                { host, ... }:
                [
                  (den.lib.policy.pipe.from "ports" [ (den.lib.policy.pipe.filter (port: port != 22)) ])
                ];
              den.aspects.igloo.includes = [ den.policies.only-web ];
            }
          )
        ];
        withConfig = readingQuirks [
          (
            { den, lib, ... }:
            {
              # The hostname battery sets networking.hostName to "igloo".
              den.aspects.igloo.includes = [ den.batteries.hostname ];
              den.aspects.firewall.firewallRules = lib.mkForce (
                { ports, config, ... }: [ "${config.networking.hostName}: ${toString (builtins.length ports)}" ]
              );
            }
          )
        ];
      };
      expected = {
        exposed = [
          "allow 22"
          "allow 2222"
          "allow 443"
          "allow 80"
        ];
        staged = [
          "allow 443"
          "allow 80"
        ];
        withConfig = [ "igloo: 3" ];
      };
    };
    # Values reading each other in a cycle fail, naming it.
    test-reading-other-quirks-cycle = {
      expr = readingQuirks [
        {
          den.aspects.ssh.ports = lib.mkForce ({ firewallRules, ... }: [ (builtins.length firewallRules) ]);
        }
      ];
      expectedError = {
        type = "ThrownError";
        msg = "read each other in a cycle: firewallRules → ports → firewallRules";
      };
    };
    # Reading only the length doesn't get past a value in a cycle.
    test-reading-other-quirks-partial-read-cycle = {
      expr = readingQuirks [
        {
          den.aspects.firewall.firewallRules = lib.mkForce (
            { ports, ... }: [ (toString (builtins.length ports)) ]
          );
          den.aspects.ssh.ports = lib.mkForce ({ firewallRules, ... }: [ 1 ]);
        }
      ];
      expectedError = {
        type = "ThrownError";
        msg = "read each other in a cycle: firewallRules → ports → firewallRules";
      };
    };
    # An exposed value can't take a quirk argument.
    test-reading-other-quirks-exposed-refused = {
      expr = readingQuirks [
        (
          { den, ... }:
          {
            den.hosts.x86_64-linux.igloo.users.tux = { };
            den.aspects.tux = {
              ports = [ 2222 ];
              firewallRules = { ports, ... }: map (port: "user ${toString port}") ports;
            };
            den.policies.share =
              { user, ... }:
              [
                (den.lib.policy.pipe.from "firewallRules" [ den.lib.policy.pipe.expose ])
              ];
            den.schema.user.includes = [ den.policies.share ];
          }
        )
      ];
      expectedError = {
        type = "ThrownError";
        msg = "takes den\\.attributes\\.ports as an argument";
      };
    };
    # Defaults fill in.
    test-typed-defaults-fill-in = {
      expr = typedGuide { value.login = "alice"; };
      expected = [
        {
          login = "alice";
          directories = [ ];
        }
      ];
    };
    # A missing field fails, naming the emitting aspect and scope.
    test-typed-error-names-source = {
      expr = typedGuide {
        value.directories = [ ".ssh" ];
      };
      expectedError = {
        type = "ThrownError";
        msg = "den\\.attributes\\.preserveHome\\.\"tux at host=igloo,system=x86_64-linux,user=tux\"\\.login.*has no value defined";
      };
    };
    # A value of the wrong type fails with "is not of type".
    test-typed-wrong-type = {
      expr = typedGuide {
        value = {
          login = "alice";
          directories = ".ssh";
        };
      };
      expectedError = {
        type = "ThrownError";
        msg = "\"tux at [^\"]*\"\\.directories.*is not of type";
      };
    };
    # Nested values are checked when read.
    test-typed-nested-when-read = {
      expr = typedGuide {
        value = {
          login = "alice";
          directories = [ 1 ];
        };
        read = e: e.login;
      };
      expected = [ "alice" ];
    };
    test-typed-nested-read-fails = {
      expr = typedGuide {
        value = {
          login = "alice";
          directories = [ 1 ];
        };
        read = e: e.directories;
      };
      expectedError = {
        type = "ThrownError";
        msg = "\"tux at [^\"]*\"\\.directories.*is not of type";
      };
    };

    test-quickstart-firewall = {
      expr = (iglooOf [ quickstart ]).networking.firewall.allowedTCPPorts;
      expected = [
        80
        443
        5432
      ];
    };

    test-quickstart-no-producers = {
      expr =
        (iglooOf [
          quickstart
          (
            { den, ... }:
            {
              den.aspects.igloo.includes = lib.mkForce [ den.aspects.networking ];
            }
          )
        ]).networking.firewall.allowedTCPPorts;
      expected = [ ];
    };

    test-scoping-isolated = {
      expr =
        let
          igloo = iglooOf [ scopingBase ];
        in
        {
          host = builtins.fromJSON igloo.environment.etc.host-q.text;
          tux = builtins.fromJSON igloo.home-manager.users.tux.home.sessionVariables.TUX_Q;
        };
      expected = {
        host = [ "from-igloo" ];
        tux = [ ];
      };
    };

    test-scoping-expose = {
      expr =
        let
          igloo = iglooOf [
            scopingBase
            scopingExpose
          ];
        in
        builtins.fromJSON igloo.environment.etc.host-q.text;
      expected = [
        "from-alice"
        "from-igloo"
        "from-tux"
      ];
    };

    test-scoping-bind-silent-vs-emitting-user = {
      expr =
        let
          silent = iglooOf [
            scopingBase
            scopingBind
          ];
          emitting = iglooOf [
            scopingBase
            scopingBind
            { den.aspects.tux.q = "from-tux"; }
          ];
        in
        {
          silent = builtins.fromJSON silent.home-manager.users.tux.home.sessionVariables.TUX_Q;
          emitting = builtins.fromJSON emitting.home-manager.users.tux.home.sessionVariables.TUX_Q;
        };
      expected = {
        silent = [ "from-igloo" ];
        emitting = [ "from-tux" ];
      };
    };

    test-scoping-pipe-as-needs-host-bind-for-user = {
      expr =
        let
          userReadsHostQ = {
            den.attributes.host-q.description = "Host q for users";
            den.aspects.tux = {
              q = "from-tux";
              homeManager =
                { host-q, ... }:
                {
                  home.sessionVariables.HOST_Q = builtins.toJSON host-q;
                };
            };
          };
          asOnly = iglooOf [
            scopingBase
            userReadsHostQ
            (
              { den, ... }:
              {
                den.policies.copy-host-q =
                  { host, ... }: [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.as "host-q") ]) ];
                den.schema.host.includes = [ den.policies.copy-host-q ];
              }
            )
          ];
          asPlusBind = iglooOf [
            scopingBase
            userReadsHostQ
            (
              { den, ... }:
              {
                den.policies.copy-host-q =
                  { host, ... }:
                  [
                    (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.as "host-q") ])
                    (den.lib.policy.pipe.from "host-q" [ ])
                  ];
                den.schema.host.includes = [ den.policies.copy-host-q ];
              }
            )
          ];
        in
        {
          asOnly = builtins.fromJSON asOnly.home-manager.users.tux.home.sessionVariables.HOST_Q;
          asPlusBind = builtins.fromJSON asPlusBind.home-manager.users.tux.home.sessionVariables.HOST_Q;
        };
      expected = {
        asOnly = [ ];
        asPlusBind = [ "from-igloo" ];
      };
    };

    test-scoping-user-nixos-reads-user-pool = {
      expr =
        let
          igloo = iglooOf [
            scopingBase
            (
              { den, ... }:
              {
                den.schema.host.includes = [ den.batteries.user-aspects ];
                den.aspects.tux = {
                  q = "from-tux";
                  nixos =
                    { q, ... }:
                    {
                      environment.etc.tux-nixos-q.text = builtins.toJSON q;
                    };
                };
              }
            )
          ];
        in
        builtins.fromJSON igloo.environment.etc.tux-nixos-q.text;
      expected = [ "from-tux" ];
    };

    test-chained-pipe-policy = {
      expr = (iglooOf [ chainedPipe ]).networking.firewall.allowedTCPPorts;
      expected = [
        80
        443
      ];
    };

    test-targeted-secrets = {
      expr =
        let
          igloo = iglooOf [ targetedSecrets ];
        in
        {
          backupSecretPath = igloo.environment.etc."backup-secret-path".text;
          otherSecrets = builtins.fromJSON igloo.environment.etc.other-secrets.text;
        };
      expected = {
        backupSecretPath = "/run/secrets/db-pass";
        otherSecrets = [ { public-note = "untargeted"; } ];
      };
    };

    test-derived-quirk = {
      expr =
        let
          igloo = iglooOf [ derivedMonitoring ];
        in
        {
          targets =
            (builtins.head (builtins.head igloo.services.prometheus.scrapeConfigs).static_configs).targets;
          rawBackends = builtins.fromJSON igloo.environment.etc.raw-backends.text;
        };
      expected = {
        targets = [
          "10.0.0.1:80"
          "10.0.0.2:443"
        ];
        rawBackends = [
          {
            addr = "10.0.0.1";
            port = 80;
          }
          {
            addr = "10.0.0.2";
            port = 443;
          }
        ];
      };
    };

    test-derived-self-target-throws = {
      expr =
        let
          igloo = iglooOf [
            (
              { den, ... }:
              {
                den.default.nixos.system.stateVersion = "25.11";
                den.hosts.x86_64-linux.igloo = { };
                den.attributes.q.description = "Self target test";
                den.aspects.igloo = {
                  q = "x";
                  nixos =
                    { q, ... }:
                    {
                      environment.etc.q.text = builtins.toJSON q;
                    };
                };
                den.policies.bad =
                  { host, ... }: [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.as "q") ]) ];
                den.schema.host.includes = [ den.policies.bad ];
              }
            )
          ];
        in
        igloo.environment.etc.q.text;
      expectedError = {
        type = "ThrownError";
        msg = "pipe.as targets its own pipe";
      };
    };

    test-context-parametric = {
      expr = builtins.fromJSON (iglooOf [ contextParametric ]).environment.etc.targets.text;
      expected = [
        {
          addr = "10.0.0.10";
          hostname = "igloo";
          port = 9100;
        }
      ];
    };

    test-config-thunk-host = {
      expr = (iglooOf [ configThunkHost ]).networking.firewall.allowedTCPPorts;
      expected = [ 2222 ];
    };

    test-config-thunk-host-without-consumer = {
      expr =
        (iglooOf [
          configThunkHost
          (
            { den, ... }:
            {
              den.aspects.igloo.includes = lib.mkForce [ den.aspects.ssh ];
            }
          )
        ]).networking.firewall.allowedTCPPorts;
      expected = [ ];
    };

    test-config-thunk-user-exposed = {
      expr = builtins.fromJSON (iglooOf [ configThunkUser ]).environment.etc.user-devs.text;
      expected = [ "tux@igloo" ];
    };

    test-includer-config-host = {
      expr = includerRow "host";
      expected = {
        sshd = true;
        keys = builtins.length (iglooOf [ (includerConfig "host") ]).services.openssh.hostKeys;
      };
    };
    test-includer-config-host-has-keys = {
      expr = (includerRow "host").keys > 0;
      expected = true;
    };
    test-includer-config-user = {
      expr = includerRow "user";
      expected = {
        sshd = false;
        keys = 0;
      };
    };
    test-same-option-name-host = {
      expr = sameOptionRow "host";
      expected = {
        received = [ true ];
        hostHasGit = true;
      };
    };
    test-same-option-name-exposed-reads-user = {
      expr = sameOptionRow "exposed";
      expected = {
        received = [ false ];
        hostHasGit = false;
      };
    };
    test-includer-config-user-aspects = {
      expr = includerRow "user-aspects";
      expected = {
        sshd = true;
        keys = 0;
      };
    };
  };

  # An EvalError that tryEval can't catch; `just ci-deep` runs it.
  flake.tests.docs-attributes-nix-unit = {
    test-includer-config-exposed-fails = {
      expr = (includerRow "exposed").keys;
      expectedError.type = "EvalError";
      expectedError.msg = "attribute '[^']*openssh[^']*' missing";
    };
  };
}
