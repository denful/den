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
  read =
    attr: modules:
    builtins.fromJSON (iglooOf (modules ++ [ (dump attr) ])).environment.etc."${attr}.json".text;

  throws = msg: {
    type = "ThrownError";
    inherit msg;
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
            { port = 80; }
            { port = 443; }
          ];
          den.aspects.dns.servicePorts = {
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
              type = lib.types.coercedTo lib.types.port (port: { inherit port; }) portEntry;
            };
          den.aspects.ssh.servicePorts = values;
          den.aspects.igloo.includes = [ den.aspects.ssh ];
        }
      )
    ];

  # "Across scopes": iceberg's value collected into igloo.
  collected =
    icebergValue:
    read "servicePorts" [
      (
        { lib, den, ... }:
        {
          den.hosts.x86_64-linux.igloo = { };
          den.hosts.x86_64-linux.iceberg = { };
          den.attributes.servicePorts = {
            description = "Network ports a service listens on";
            type = lib.types.submodule {
              options.port = lib.mkOption { type = lib.types.port; };
            };
          };
          den.policies.fleet-ports = _: [
            (den.lib.policy.pipe.from "servicePorts" [
              (den.lib.policy.pipe.collectAll ({ host, ... }: true))
            ])
          ];
          den.aspects.igloo.includes = [ den.policies.fleet-ports ];
          den.aspects.igloo.servicePorts.port = 22;
          den.aspects.iceberg.servicePorts = icebergValue;
        }
      )
    ];

  # "Across scopes": a pipe stage makes a new, unchecked result.
  derived =
    derive:
    read "openPorts" [
      (
        { lib, den, ... }:
        {
          den.hosts.x86_64-linux.igloo = { };
          den.attributes.servicePorts = {
            description = "Network ports a service listens on";
            type = lib.types.submodule {
              options.port = lib.mkOption { type = lib.types.port; };
            };
          };
          den.attributes.openPorts = {
            description = "Port numbers to open";
            type = lib.types.port;
          };
          den.policies.open-ports = _: [
            (den.lib.policy.pipe.from "servicePorts" [
              (den.lib.policy.pipe.transform derive)
              (den.lib.policy.pipe.as "openPorts")
            ])
          ];
          den.aspects.igloo.includes = [ den.policies.open-ports ];
          den.aspects.igloo.servicePorts.port = 80;
        }
      )
    ];

  # "Across scopes": a transform that stays in servicePorts' own pipe.
  transformed =
    derive:
    read "servicePorts" [
      (
        { lib, den, ... }:
        {
          den.hosts.x86_64-linux.igloo = { };
          den.attributes.servicePorts = {
            description = "Network ports a service listens on";
            type = lib.types.submodule {
              options.port = lib.mkOption { type = lib.types.port; };
            };
          };
          den.policies.label-ports =
            { host, ... }:
            [ (den.lib.policy.pipe.from "servicePorts" [ (den.lib.policy.pipe.transform derive) ]) ];
          den.schema.host.includes = [ den.policies.label-ports ];
          den.aspects.igloo.servicePorts.port = 80;
        }
      )
    ];

  # "Declare a type": the firewall module with extra emitters, reading the pool.
  poolWith = extra: read "servicePorts" (firewall extra);

  # A bare declaration with one reader on igloo and the given emitters.
  bare =
    extra:
    read "servicePorts" (
      [
        (
          { lib, ... }:
          {
            den.hosts.x86_64-linux.igloo = { };
            den.hosts.x86_64-linux.iceberg = { };
            den.attributes.servicePorts = {
              description = "Network ports a service listens on";
              type = lib.types.submodule {
                options.port = lib.mkOption { type = lib.types.port; };
              };
            };
          }
        )
      ]
      ++ extra
    );
  bareOn =
    hostName: extra:
    builtins.fromJSON
      (hostOf hostName (
        [
          (
            { lib, ... }:
            {
              den.hosts.x86_64-linux.igloo = { };
              den.hosts.x86_64-linux.iceberg = { };
              den.attributes.servicePorts = {
                description = "Network ports a service listens on";
                type = lib.types.submodule {
                  options.port = lib.mkOption { type = lib.types.port; };
                };
              };
            }
          )
          (dump "servicePorts")
        ]
        ++ extra
      )).environment.etc."servicePorts.json".text;

  # "Evolving a type": the declaration before and after a new field, and old
  # values that still fit.
  evolve =
    field: values:
    read "backupTargets" [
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
          den.aspects.postgres.backupTargets = values;
          den.aspects.igloo.includes = [ den.aspects.postgres ];
        }
      )
    ];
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
          port = 80;
          protocol = "tcp";
        }
        {
          port = 443;
          protocol = "tcp";
        }
        {
          port = 53;
          protocol = "udp";
        }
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

    # Reading errors 1: a value outside the enum.
    test-error-enum = {
      expr = firewallOf [
        {
          den.aspects.dns.servicePorts = lib.mkForce {
            port = 53;
            protocol = "upd";
          };
        }
      ];
      expectedError = throws "A definition for option `den\\.attributes\\.servicePorts\\.\"dns at host=igloo,system=x86_64-linux\"\\.protocol' is not of type `one of \"tcp\", \"udp\"'";
    };
    # Reading errors 2: a missing field without a default.
    test-error-missing = {
      expr = firewallOf [
        {
          den.aspects.dns.servicePorts = lib.mkForce { protocol = "udp"; };
        }
      ];
      expectedError = throws "The option `den\\.attributes\\.servicePorts\\.\"dns at host=igloo,system=x86_64-linux\"\\.port' was accessed but has no value defined";
    };
    # Reading errors 3: a type that describes a list, given one list element.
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

    # Defaults and normalisation: a bare port becomes a full entry.
    test-coerced = {
      expr = coerced [
        22
        {
          port = 2222;
          protocol = "udp";
        }
      ];
      expected = [
        {
          port = 22;
          protocol = "tcp";
        }
        {
          port = 2222;
          protocol = "udp";
        }
      ];
    };

    # Across scopes: a collected value is checked at its source.
    test-collected-ok = {
      expr = map (s: s.port) (collected {
        port = 53;
      });
      expected = [
        22
        53
      ];
    };
    test-collected-names-source = {
      expr = collected { port = "53"; };
      expectedError = throws "den\\.attributes\\.servicePorts\\.\"iceberg at host=iceberg,system=x86_64-linux\"\\.port' is not of type";
    };
    # Across scopes: a transform's result isn't checked, even into a typed attribute.
    # The printed policy: port numbers into openPorts.
    test-derived-ports = {
      expr = derived (s: s.port);
      expected = [ 80 ];
    };
    # pipe.as output into a typed attribute is checked against the target's
    # type once den-f9's Task C PR lands; its cells (a bad derived value fails,
    # naming the pipe) get written against that PR. Until then only the
    # printed policy's valid result is checked, above.
    # A transform that stays in its own attribute isn't checked.
    test-transform-own-attribute-unchecked = {
      expr = transformed (s: "port ${toString s.port}");
      expected = [ "port 80" ];
    };
    # Reading errors: an anonymous inline aspect is shown by position.
    test-error-anonymous-label = {
      expr =
        (iglooOf [
          (
            { lib, ... }:
            {
              den.hosts.x86_64-linux.igloo = { };
              den.attributes.servicePorts = {
                description = "Network ports a service listens on";
                type = lib.types.submodule {
                  options.port = lib.mkOption { type = lib.types.port; };
                };
              };
            }
          )
          (
            { den, ... }:
            {
              den.aspects.igloo.includes = [ { servicePorts.port = "22"; } ];
            }
          )
        ]).networking.hostName;
      expectedError = throws "den\\.attributes\\.servicePorts\\.\"igloo/<anon>:0 at host=igloo,system=x86_64-linux\"\\.port' is not of type";
    };
    # Testing in your own CI: the printed nix-unit test, with the "Declare a
    # type" module standing in for ./modules.
    test-ci-snippet = {
      expr =
        (lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            { den.default.nixos.system.stateVersion = "25.11"; }
          ]
          ++ firewall [ ]
          ++ [
            {
              den.aspects.igloo.servicePorts = {
                port = "53";
              };
            }
          ];
        }).config.flake.nixosConfigurations.igloo.config.networking.firewall.allowedTCPPorts;
      expectedError = {
        type = "ThrownError";
        msg = "den\\.attributes\\.servicePorts\\..*\\.port' is not of type";
      };
    };
    # The reader argument isn't a module argument of the host's NixOS config.
    # (pkgs is one, as a control.)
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
      expr = bare [
        (
          { den, ... }:
          {
            den.aspects.a.servicePorts.port = 1;
            den.aspects.b.servicePorts.port = 1;
            den.aspects.igloo.includes = [
              den.aspects.a
              den.aspects.b
            ];
          }
        )
      ];
      expected = [
        { port = 1; }
        { port = 1; }
      ];
    };
    # A parametric value, checked for each host it's emitted for.
    test-parametric-value =
      let
        module =
          { den, ... }:
          {
            den.aspects.web.servicePorts =
              { host, ... }:
              {
                port = if host.name == "igloo" then 80 else 8080;
              };
            den.aspects.igloo.includes = [ den.aspects.web ];
            den.aspects.iceberg.includes = [ den.aspects.web ];
          };
      in
      {
        expr = map (h: bareOn h [ module ]) [
          "igloo"
          "iceberg"
        ];
        expected = [
          [ { port = 80; } ]
          [ { port = 8080; } ]
        ];
      };
    # A wrong value fails when its host is evaluated, even if nothing reads it.
    test-unread-value-fails = {
      expr =
        (iglooOf [
          (
            { lib, ... }:
            {
              den.hosts.x86_64-linux.igloo = { };
              den.attributes.servicePorts = {
                description = "Network ports a service listens on";
                type = lib.types.submodule {
                  options.port = lib.mkOption { type = lib.types.port; };
                };
              };
              den.aspects.igloo.servicePorts.port = "53";
            }
          )
        ]).networking.hostName;
      expectedError = throws "den\\.attributes\\.servicePorts\\.\"igloo at host=igloo,system=x86_64-linux\"\\.port' is not of type";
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
    # Evolving a type: a new field with a default leaves old values valid.
    test-evolve-default = {
      expr = evolve (
        lib:
        lib.mkOption {
          type = lib.types.ints.positive;
          default = 7;
        }
      ) { postgres.paths = [ "/var/lib/postgresql" ]; };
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
      expr = evolve (lib: lib.mkOption { type = lib.types.ints.positive; }) {
        postgres.paths = [ "/var/lib/postgresql" ];
      };
      expectedError = throws "den\\.attributes\\.backupTargets\\.\"postgres at host=igloo,system=x86_64-linux\"\\.postgres\\.keepDaily' was accessed but has no value defined";
    };
  };
}
