# Backs docs/src/content/docs/guides/typed-attributes.mdx.
# Evaluates every printed block on den's real defaults (plain lib.evalModules + inputs.den.flakeModule).
{ inputs, lib, ... }:
let
  evalReal =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        { den.default.nixos.system.stateVersion = "25.11"; }
      ]
      ++ modules;
    }).config;

  hostOf = name: modules: (evalReal modules).flake.nixosConfigurations.${name}.config;
  iglooOf = hostOf "igloo";

  # Reads a host's /etc/<attr>.json, written by `dump`.
  dump =
    attr:
    { den, ... }:
    {
      # Den passes an attribute to a class module that names it as an
      # argument, so each attribute gets its own reader.
      den.aspects."dump-${attr}".nixos =
        let
          write = v: { environment.etc."${attr}.json".text = builtins.toJSON v; };
        in
        {
          servicePorts = { servicePorts, ... }: write servicePorts;
          openPorts = { openPorts, ... }: write openPorts;
          backupTargets = { backupTargets, ... }: write backupTargets;
          trustedHosts = { trustedHosts, ... }: write trustedHosts;
          a = { a, ... }: write a;
        }
        .${attr};
      den.default.includes = [ den.aspects."dump-${attr}" ];
    };
  readOn =
    hostName: attr: modules:
    builtins.fromJSON
      (hostOf hostName (modules ++ [ (dump attr) ])).environment.etc."${attr}.json".text;
  read = readOn "igloo";

  throws = msg: {
    type = "ThrownError";
    inherit msg;
  };

  # The servicePorts declaration both printed firewall modules share.
  servicePortsDecl = lib: {
    description = "Network ports a service listens on";
    type = lib.types.submodule {
      options.service = lib.mkOption { type = lib.types.str; };
      options.port = lib.mkOption { type = lib.types.port; };
      options.protocol = lib.mkOption {
        type = lib.types.enum [
          "tcp"
          "udp"
        ];
        default = "tcp";
      };
    };
  };

  # "Declare a type": the printed module, then `patch` on top.
  firewall =
    patch:
    [
      (
        { lib, den, ... }:
        {
          den.hosts.x86_64-linux.igloo = { };

          den.attributes.servicePorts = {
            description = "Network ports a service listens on";
            type = lib.types.submodule {
              options.service = lib.mkOption { type = lib.types.str; };
              options.port = lib.mkOption { type = lib.types.port; };
              options.protocol = lib.mkOption {
                type = lib.types.enum [
                  "tcp"
                  "udp"
                ];
                default = "tcp";
              };
            };
          };

          den.aspects.web.servicePorts = [
            {
              service = "http";
              port = 80;
            }
            {
              service = "https";
              port = 443;
            }
          ];
          den.aspects.dns.servicePorts = {
            service = "dns";
            port = 53;
            protocol = "udp";
          };

          den.aspects.firewall.nixos =
            { servicePorts, ... }:
            let
              portsFor = protocol: map (s: s.port) (lib.filter (s: s.protocol == protocol) servicePorts);
            in
            {
              networking.firewall.allowedTCPPorts = portsFor "tcp";
              networking.firewall.allowedUDPPorts = portsFor "udp";
            };

          den.aspects.igloo.includes = [
            den.aspects.web
            den.aspects.dns
            den.aspects.firewall
          ];
        }
      )
    ]
    ++ patch;
  firewallOf = patch: {
    tcp = (iglooOf (firewall patch)).networking.firewall.allowedTCPPorts;
    udp = (iglooOf (firewall patch)).networking.firewall.allowedUDPPorts;
  };

  # "Sharing typed values across hosts": the printed two-host module.
  fleet =
    patch:
    [
      (
        { lib, den, ... }:
        let
          inherit (den.lib.policy) pipe;
        in
        {
          den.hosts.x86_64-linux.igloo = { };
          den.hosts.x86_64-linux.iceberg = { };

          den.attributes.servicePorts = {
            description = "Network ports a service listens on";
            type = lib.types.submodule {
              options.service = lib.mkOption { type = lib.types.str; };
              options.port = lib.mkOption { type = lib.types.port; };
              options.protocol = lib.mkOption {
                type = lib.types.enum [
                  "tcp"
                  "udp"
                ];
                default = "tcp";
              };
            };
          };

          den.aspects.web.servicePorts = [
            {
              service = "http";
              port = 80;
            }
            {
              service = "https";
              port = 443;
            }
          ];
          den.aspects.dns.servicePorts = {
            service = "dns";
            port = 53;
            protocol = "udp";
          };

          # Every host collects every host's servicePorts, each tagged with its source.
          den.policies.fleet-ports =
            {
              host,
              user ? null,
              ...
            }:
            lib.optional (user == null) (
              pipe.from "servicePorts" [
                (pipe.collectAll ({ host, ... }: true))
                pipe.withProvenance
              ]
            );
          den.schema.host.includes = [ den.policies.fleet-ports ];

          # Each host opens only the ports of its own services.
          den.aspects.firewall.nixos =
            { host, servicePorts, ... }:
            let
              own = map (entry: entry.value) (
                lib.filter (entry: entry.source.host.name == host.name) servicePorts
              );
              portsFor = protocol: map (s: s.port) (lib.filter (s: s.protocol == protocol) own);
            in
            {
              networking.firewall.allowedTCPPorts = portsFor "tcp";
              networking.firewall.allowedUDPPorts = portsFor "udp";
            };

          den.aspects.igloo.includes = [
            den.aspects.web
            den.aspects.firewall
          ];
          den.aspects.iceberg.includes = [
            den.aspects.dns
            den.aspects.firewall
          ];
        }
      )
    ]
    ++ patch;
  fleetFirewall = patch: name: {
    tcp = (hostOf name (fleet patch)).networking.firewall.allowedTCPPorts;
    udp = (hostOf name (fleet patch)).networking.firewall.allowedUDPPorts;
  };

  # "The type describes one entry": the mistaken `listOf` declaration.
  listOfMistake = type: [
    (
      { lib, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.attributes.trustedHosts = {
          description = "Hosts this machine trusts";
          type = type lib;
        };
        den.aspects.igloo.trustedHosts = [
          "iceberg"
          "floe"
        ];
      }
    )
  ];

  # "Shape patterns": one declaration, values from named aspects p0, p1, ...
  pattern =
    type: values:
    read "a" [
      (
        { lib, den, ... }:
        {
          den.hosts.x86_64-linux.igloo = { };
          den.attributes.a = {
            description = "a pattern";
            type = type lib;
          };
          den.aspects =
            lib.listToAttrs (lib.imap0 (i: v: lib.nameValuePair "p${toString i}" { a = v; }) values)
            // {
              igloo.includes = lib.imap0 (i: _: den.aspects."p${toString i}") values;
            };
        }
      )
    ];

  backupType =
    lib:
    lib.types.attrsOf (
      lib.types.submodule {
        options.paths = lib.mkOption { type = lib.types.listOf lib.types.str; };
        options.keepDaily = lib.mkOption {
          type = lib.types.ints.positive;
          default = 7;
        };
      }
    );

  # A bare servicePorts declaration (the shared one), with the given emitters.
  bareModules =
    extra:
    [
      (
        { lib, ... }:
        {
          den.hosts.x86_64-linux.igloo = { };
          den.hosts.x86_64-linux.iceberg = { };
          den.attributes.servicePorts = servicePortsDecl lib;
        }
      )
    ]
    ++ extra;
  bare = extra: read "servicePorts" (bareModules extra);
  bareOn = hostName: extra: readOn hostName "servicePorts" (bareModules extra);

  # "Defaults and normalisation": the coercedTo declaration.
  coerced =
    values:
    read "servicePorts" [
      (
        { lib, den, ... }:
        {
          den.hosts.x86_64-linux.igloo = { };
          den.attributes.servicePorts =
            let
              portEntry = lib.types.submodule {
                options.service = lib.mkOption { type = lib.types.str; };
                options.port = lib.mkOption { type = lib.types.port; };
                options.protocol = lib.mkOption {
                  type = lib.types.enum [
                    "tcp"
                    "udp"
                  ];
                  default = "tcp";
                };
              };
            in
            {
              description = "Network ports a service listens on";
              type = lib.types.coercedTo lib.types.port (port: {
                service = "port-${toString port}";
                inherit port;
              }) portEntry;
            };
          den.aspects.ssh.servicePorts = values;
          den.aspects.igloo.includes = [ den.aspects.ssh ];
        }
      )
    ];

  # "Sharing typed values across hosts": the printed pipe.as policy.
  derived =
    {
      derive,
      transformed ? false,
      openPortsType ? lib: lib.types.port,
    }:
    read (if transformed then "servicePorts" else "openPorts") (bareModules [
      (
        { lib, den, ... }:
        {
          den.attributes.openPorts = {
            description = "Port numbers to open";
            type = openPortsType lib;
          };
          den.policies.open-ports =
            {
              host,
              user ? null,
              ...
            }:
            lib.optional (user == null) (
              den.lib.policy.pipe.from "servicePorts" (
                [ (den.lib.policy.pipe.transform derive) ]
                ++ lib.optional (!transformed) (den.lib.policy.pipe.as "openPorts")
              )
            );
          den.schema.host.includes = [ den.policies.open-ports ];
          den.aspects.igloo.servicePorts = {
            service = "http";
            port = 80;
          };
        }
      )
    ]);

  # "Evolving a type": the printed declaration and producer, with `field` as
  # keepDaily's option, and `paths` as the producer's paths.
  evolve =
    {
      field,
      paths ? [ "/var/lib/postgresql" ],
      readField ? null,
    }:
    let
      modules = [
        (
          { lib, den, ... }:
          {
            den.hosts.x86_64-linux.igloo = { };
            den.attributes.backupTargets = {
              description = "Named backup jobs and the paths each one saves";
              type = lib.types.attrsOf (
                lib.types.submodule {
                  options.paths = lib.mkOption { type = lib.types.listOf lib.types.str; };
                  options.keepDaily = field lib;
                }
              );
            };
            den.aspects.postgres.backupTargets.postgres.paths = paths;
            den.aspects.igloo.includes = [ den.aspects.postgres ];
          }
        )
      ];
    in
    if readField == null then
      read "backupTargets" modules
    else
      # A reader that uses only one field of each target.
      (iglooOf (
        modules
        ++ [
          (
            { den, ... }:
            {
              den.aspects.field-reader.nixos =
                { backupTargets, ... }:
                {
                  environment.etc."field.json".text = builtins.toJSON (
                    map (t: lib.mapAttrs (_: v: v.${readField}) t) backupTargets
                  );
                };
              den.aspects.igloo.includes = [ den.aspects.field-reader ];
            }
          )
        ]
      )).environment.etc."field.json".text;
  keepDailyDefault =
    lib:
    lib.mkOption {
      type = lib.types.ints.positive;
      default = 7;
    };
in
{
  flake.tests.docs-typed-attributes = {
    # Declare a type: defaults fill in, and the reader splits by protocol.
    test-declare-firewall = {
      expr = firewallOf [ ];
      expected = {
        tcp = [
          80
          443
        ];
        udp = [ 53 ];
      };
    };
    # The pool the reader sees: one entry per list element, defaults filled in.
    test-declare-pool = {
      expr = read "servicePorts" (firewall [ ]);
      expected = [
        {
          service = "http";
          port = 80;
          protocol = "tcp";
        }
        {
          service = "https";
          port = 443;
          protocol = "tcp";
        }
        {
          service = "dns";
          port = 53;
          protocol = "udp";
        }
      ];
    };
    # The reader argument isn't a module argument of the host's NixOS config
    # (pkgs is one, as a control).
    test-reader-not-module-arg = {
      expr =
        let
          args = (evalReal (firewall [ ])).flake.nixosConfigurations.igloo._module.args;
        in
        {
          servicePorts = args ? servicePorts;
          pkgs = args ? pkgs;
        };
      expected = {
        servicePorts = false;
        pkgs = true;
      };
    };
    # Pool order: the host's own value, then included aspects in includes order.
    test-pool-order = {
      expr = map (e: e.service) (bare [
        (
          { den, ... }:
          {
            den.aspects.a.servicePorts = {
              service = "a";
              port = 1;
            };
            den.aspects.b.servicePorts = {
              service = "b";
              port = 2;
            };
            den.aspects.igloo.servicePorts = {
              service = "own";
              port = 3;
            };
            den.aspects.igloo.includes = [
              den.aspects.b
              den.aspects.a
            ];
          }
        )
      ]);
      expected = [
        "own"
        "b"
        "a"
      ];
    };
    # Nothing emits: the reader gets an empty pool.
    test-empty-pool = {
      expr = bare [ ];
      expected = [ ];
    };
    # An aspect no host includes adds nothing, and its value isn't checked.
    test-not-included-unchecked = {
      expr = bare [ { den.aspects.unused.servicePorts.port = "not a port"; } ];
      expected = [ ];
    };
    # Duplicates are kept.
    test-duplicates-kept = {
      expr = map (e: e.port) (bare [
        (
          { den, ... }:
          {
            den.aspects.a.servicePorts = {
              service = "x";
              port = 1;
            };
            den.aspects.b.servicePorts = {
              service = "x";
              port = 1;
            };
            den.aspects.igloo.includes = [
              den.aspects.a
              den.aspects.b
            ];
          }
        )
      ]);
      expected = [
        1
        1
      ];
    };
    # The string shorthand declares an untyped attribute.
    test-string-shorthand = {
      expr =
        (evalReal [
          {
            den.attributes.notes = "Free-form notes";
          }
        ]).den.attributes.notes;
      expected = {
        name = "notes";
        description = "Free-form notes";
        type = null;
      };
    };

    # Reading errors: a value outside the enum.
    test-error-enum = {
      expr =
        (iglooOf (firewall [
          {
            den.aspects.dns.servicePorts = lib.mkForce {
              service = "dns";
              port = 53;
              protocol = "upd";
            };
          }
        ])).networking.hostName;
      expectedError = throws "A definition for option `den\\.attributes\\.servicePorts\\.\"dns at host=igloo,system=x86_64-linux\"\\.protocol' is not of type `one of \"tcp\", \"udp\"'";
    };
    # Reading errors: a missing field without a default.
    test-error-missing = {
      expr = firewallOf [
        {
          den.aspects.dns.servicePorts = lib.mkForce {
            service = "dns";
            protocol = "udp";
          };
        }
      ];
      expectedError = throws "The option `den\\.attributes\\.servicePorts\\.\"dns at host=igloo,system=x86_64-linux\"\\.port' was accessed but has no value defined";
    };
    # Reading errors: an anonymous inline aspect is shown by position.
    test-error-anonymous-label = {
      expr =
        (iglooOf (bareModules [
          (
            { den, ... }:
            {
              den.aspects.igloo.includes = [
                {
                  servicePorts = {
                    service = "ssh";
                    port = "22";
                  };
                }
              ];
            }
          )
        ])).networking.hostName;
      expectedError = throws "den\\.attributes\\.servicePorts\\.\"igloo/<anon>:0 at host=igloo,system=x86_64-linux\"\\.port' is not of type";
    };
    # A wrong top-level field fails when its host is evaluated, even unread.
    test-unread-value-fails = {
      expr =
        (iglooOf (bareModules [
          {
            den.aspects.igloo.servicePorts = {
              service = "dns";
              port = "53";
            };
          }
        ])).networking.hostName;
      expectedError = throws "den\\.attributes\\.servicePorts\\.\"igloo at host=igloo,system=x86_64-linux\"\\.port' is not of type";
    };
    # A nested value: unread, no error; read, the printed error.
    test-nested-unread = {
      expr = builtins.fromJSON (evolve {
        field = keepDailyDefault;
        paths = [
          "/var/lib/postgresql"
          42
        ];
        readField = "keepDaily";
      });
      expected = [ { postgres = 7; } ];
    };
    test-nested-read = {
      expr = evolve {
        field = keepDailyDefault;
        paths = [
          "/var/lib/postgresql"
          42
        ];
        readField = "paths";
      };
      expectedError = throws "den\\.attributes\\.backupTargets\\.\"postgres at host=igloo,system=x86_64-linux\"\\.postgres\\.paths\\.\"\\[definition 1-entry 2\\]\"' is not of type `string'";
    };

    # The type describes one entry: listOf given list elements.
    test-error-listof = {
      expr = read "trustedHosts" (listOfMistake (lib: lib.types.listOf lib.types.str));
      expectedError = throws "A definition for option `den\\.attributes\\.trustedHosts\\.\"igloo at host=igloo,system=x86_64-linux\"' is not of type `list of string'";
    };
    # The fix: the type of one entry.
    test-listof-fixed = {
      expr = read "trustedHosts" (listOfMistake (lib: lib.types.str));
      expected = [
        "iceberg"
        "floe"
      ];
    };
    # One entry that is itself a list, for a listOf type.
    test-listof-nested-entry = {
      expr = read "trustedHosts" (
        listOfMistake (lib: lib.types.listOf lib.types.str)
        ++ [
          {
            den.aspects.igloo.trustedHosts = lib.mkForce [
              [
                "iceberg"
                "floe"
              ]
            ];
          }
        ]
      );
      expected = [
        [
          "iceberg"
          "floe"
        ]
      ];
    };

    # Shape patterns. Each accepted value as the reader sees it.
    test-pattern-scalar = {
      expr = pattern (lib: lib.types.str) [
        "a"
        [
          "b"
          "c"
        ]
      ];
      expected = [
        "a"
        "b"
        "c"
      ];
    };
    test-pattern-enum = {
      expr = pattern (
        lib:
        lib.types.enum [
          "tcp"
          "udp"
        ]
      ) [ "udp" ];
      expected = [ "udp" ];
    };
    test-pattern-enum-rejects = {
      expr = pattern (
        lib:
        lib.types.enum [
          "tcp"
          "udp"
        ]
      ) [ "icmp" ];
      expectedError = throws "is not of type `one of \"tcp\", \"udp\"'";
    };
    test-pattern-attrsof = {
      expr = pattern backupType [
        { postgres.paths = [ "/var/lib/postgresql" ]; }
        {
          etc = {
            paths = [ "/etc/nixos" ];
            keepDaily = 30;
          };
        }
      ];
      expected = [
        {
          postgres = {
            paths = [ "/var/lib/postgresql" ];
            keepDaily = 7;
          };
        }
        {
          etc = {
            paths = [ "/etc/nixos" ];
            keepDaily = 30;
          };
        }
      ];
    };
    # mergeAttrsList over the pool: the later of two equal names wins.
    test-pattern-attrsof-merge-later-wins = {
      expr = lib.mergeAttrsList (
        pattern backupType [
          { etc.paths = [ "/etc/one" ]; }
          { etc.paths = [ "/etc/two" ]; }
        ]
      );
      expected = {
        etc = {
          paths = [ "/etc/two" ];
          keepDaily = 7;
        };
      };
    };
    # nullOr as the entry type: null is an entry of its own.
    test-pattern-nullor = {
      expr = pattern (lib: lib.types.nullOr lib.types.str) [
        null
        "tux"
      ];
      expected = [
        null
        "tux"
      ];
    };
    test-pattern-either = {
      expr = pattern (lib: lib.types.either lib.types.port lib.types.str) [
        22
        "ssh"
      ];
      expected = [
        22
        "ssh"
      ];
    };
    test-pattern-either-rejects = {
      expr = pattern (lib: lib.types.either lib.types.port lib.types.str) [ true ];
      expectedError = throws "is not of type `16 bit unsigned integer; between 0 and 65535 \\(both inclusive\\) or string'";
    };
    # A parametric value, checked for each host it's emitted for; an aspect on
    # two hosts adds to each host's own pool.
    test-parametric-value =
      let
        module =
          { den, ... }:
          {
            den.aspects.web.servicePorts =
              { host, ... }:
              {
                service = "http";
                port = if host.name == "igloo" then 80 else 8080;
              };
            den.aspects.igloo.includes = [ den.aspects.web ];
            den.aspects.iceberg.includes = [ den.aspects.web ];
          };
      in
      {
        expr = map (h: map (e: e.port) (bareOn h [ module ])) [
          "igloo"
          "iceberg"
        ];
        expected = [
          [ 80 ]
          [ 8080 ]
        ];
      };

    # Defaults and normalisation: a bare port becomes a full entry.
    test-coerced = {
      expr = coerced [
        22
        {
          service = "mosh";
          port = 60001;
          protocol = "udp";
        }
      ];
      expected = [
        {
          service = "port-22";
          port = 22;
          protocol = "tcp";
        }
        {
          service = "mosh";
          port = 60001;
          protocol = "udp";
        }
      ];
    };

    # Sharing across hosts: each host opens only its own services' ports.
    test-fleet-firewall = {
      expr = {
        igloo = fleetFirewall [ ] "igloo";
        iceberg = fleetFirewall [ ] "iceberg";
      };
      expected = {
        igloo = {
          tcp = [
            80
            443
          ];
          udp = [ ];
        };
        iceberg = {
          tcp = [ ];
          udp = [ 53 ];
        };
      };
    };
    # igloo's pool: three entries, each { value; source; }.
    test-fleet-pool = {
      expr =
        builtins.fromJSON
          (hostOf "igloo" (fleet [
            (
              { den, ... }:
              {
                den.aspects.pool-reader.nixos =
                  { servicePorts, ... }:
                  {
                    environment.etc."pool.json".text = builtins.toJSON (
                      map (e: {
                        inherit (e.value) service;
                        source = e.source.host.name;
                      }) servicePorts
                    );
                  };
                den.aspects.igloo.includes = [ den.aspects.pool-reader ];
              }
            )
          ])).environment.etc."pool.json".text;
      expected = [
        {
          service = "http";
          source = "igloo";
        }
        {
          service = "https";
          source = "igloo";
        }
        {
          service = "dns";
          source = "iceberg";
        }
      ];
    };
    # A collected value is checked at its source.
    test-fleet-error-names-source = {
      expr = fleetFirewall [
        {
          den.aspects.dns.servicePorts = lib.mkForce {
            service = "dns";
            port = "53";
          };
        }
      ] "igloo";
      expectedError = throws "den\\.attributes\\.servicePorts\\.\"dns at host=iceberg,system=x86_64-linux\"\\.port' is not of type";
    };
    # Evaluating iceberg fails on the same value.
    test-fleet-error-iceberg-too = {
      expr =
        (hostOf "iceberg" (fleet [
          {
            den.aspects.dns.servicePorts = lib.mkForce {
              service = "dns";
              port = "53";
            };
          }
        ])).networking.hostName;
      expectedError = throws "den\\.attributes\\.servicePorts\\.\"dns at host=iceberg,system=x86_64-linux\"\\.port' is not of type";
    };
    # Without any policy, a wrong value on iceberg fails igloo's evaluation.
    test-other-host-value-fails-without-policy = {
      expr =
        (iglooOf (bareModules [
          {
            den.aspects.iceberg.servicePorts = {
              service = "dns";
              port = "53";
            };
          }
        ])).networking.hostName;
      expectedError = throws "den\\.attributes\\.servicePorts\\.\"iceberg at host=iceberg,system=x86_64-linux\"\\.port' is not of type";
    };
    # Collecting only some hosts: a host attribute in the predicate.
    test-fleet-public-only = {
      expr =
        builtins.fromJSON
          (hostOf "igloo" (fleet [
            (
              { den, lib, ... }:
              {
                den.hosts.x86_64-linux.iceberg.public = true;
                den.hosts.x86_64-linux.floe = { };
                den.aspects.floe.servicePorts = {
                  service = "ntp";
                  port = 123;
                  protocol = "udp";
                };
                den.policies.fleet-ports = lib.mkForce (
                  {
                    host,
                    user ? null,
                    ...
                  }:
                  lib.optional (user == null) (
                    den.lib.policy.pipe.from "servicePorts" [
                      (den.lib.policy.pipe.collectAll ({ host, ... }: host.public or false))
                      den.lib.policy.pipe.withProvenance
                    ]
                  )
                );
                den.aspects.pool-reader.nixos =
                  { servicePorts, ... }:
                  {
                    environment.etc."pool.json".text = builtins.toJSON (
                      map (e: "${e.source.host.name}:${e.value.service}") servicePorts
                    );
                  };
                den.aspects.igloo.includes = [ den.aspects.pool-reader ];
              }
            )
          ])).environment.etc."pool.json".text;
      expected = [
        "igloo:http"
        "igloo:https"
        "iceberg:dns"
      ];
    };
    # pipe.as: the printed policy's result.
    test-derived-ports = {
      expr = derived { derive = s: s.port; };
      expected = [ 80 ];
    };
    # pipe.as into a typed target: a value that doesn't fit is refused, and the
    # error names the pipe.
    test-derived-typed-refused = {
      expr = derived { derive = s: "port ${toString s.port}"; };
      expectedError = throws "den\\.attributes\\.openPorts\\.\"pipe\\.as from servicePorts at host=igloo,system=x86_64-linux\"' is not of type `16 bit unsigned integer";
    };
    # With a submodule target, the path goes on to name the field.
    test-derived-typed-submodule-field = {
      expr = derived {
        derive = s: { port = "port ${toString s.port}"; };
        openPortsType =
          lib:
          lib.types.submodule {
            options.port = lib.mkOption { type = lib.types.port; };
          };
      };
      expectedError = throws "den\\.attributes\\.openPorts\\.\"pipe\\.as from servicePorts at host=igloo,system=x86_64-linux\"\\.port' is not of type";
    };
    # pipe.as into a typed target fills in the target type's defaults.
    test-derived-typed-defaults = {
      expr = derived {
        derive = s: { inherit (s) port; };
        openPortsType =
          lib:
          lib.types.submodule {
            options.port = lib.mkOption { type = lib.types.port; };
            options.protocol = lib.mkOption {
              type = lib.types.enum [
                "tcp"
                "udp"
              ];
              default = "tcp";
            };
          };
      };
      expected = [
        {
          port = 80;
          protocol = "tcp";
        }
      ];
    };
    # A transform in a pipe without pipe.as isn't checked.
    test-transform-own-attribute-unchecked = {
      expr = derived {
        derive = s: "port ${toString s.port}";
        transformed = true;
      };
      expected = [ "port 80" ];
    };

    # Evolving a type: a new field with a default leaves old values valid.
    test-evolve-default = {
      expr = evolve { field = keepDailyDefault; };
      expected = [
        {
          postgres = {
            paths = [ "/var/lib/postgresql" ];
            keepDaily = 7;
          };
        }
      ];
    };
    # Making it required: every value that doesn't set it fails, by name.
    test-evolve-required = {
      expr = evolve { field = lib: lib.mkOption { type = lib.types.ints.positive; }; };
      expectedError = throws "den\\.attributes\\.backupTargets\\.\"postgres at host=igloo,system=x86_64-linux\"\\.postgres\\.keepDaily' was accessed but has no value defined";
    };
  };
}
