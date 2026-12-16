# Backs templates/typed-attributes and docs/src/content/docs/tutorials/typed-attributes.mdx.
# It evaluates the template's own modules, which `nix flake init` copies.
{ inputs, lib, ... }:
let
  fleet =
    extra:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ (inputs.import-tree ../../../typed-attributes/modules) ] ++ extra;
    }).config;

  host = extra: name: (fleet extra).flake.nixosConfigurations.${name}.config;

  services = extra: name: builtins.fromJSON (host extra name).environment.etc."services.json".text;
  byHostPort = lib.sort (
    a: b:
    builtins.toJSON [
      a.host
      a.port
      a.protocol
    ] < builtins.toJSON [
      b.host
      b.port
      b.protocol
    ]
  );
  persistRules =
    n:
    lib.sort lib.lessThan (lib.filter (lib.hasInfix " /persist/") (host [ ] n).systemd.tmpfiles.rules);
in
{
  flake.tests.docs-typed-attributes-template = {
    # Each host opens only the ports of the services it runs, with the
    # protocol default (tcp) filled in.
    test-firewall = {
      expr = lib.genAttrs [ "igloo" "iceberg" ] (n: {
        tcp = lib.sort lib.lessThan (host [ ] n).networking.firewall.allowedTCPPorts;
        udp = (host [ ] n).networking.firewall.allowedUDPPorts;
      });
      expected = {
        igloo = {
          tcp = [
            80
            443
            5432
          ];
          udp = [ ];
        };
        iceberg = {
          tcp = [ 53 ];
          udp = [ 53 ];
        };
      };
    };

    # Every host lists every service in the fleet, with the host that runs it.
    test-service-directory = {
      expr = map (h: byHostPort (services [ ] h)) [
        "igloo"
        "iceberg"
      ];
      expected =
        let
          all = byHostPort [
            {
              host = "iceberg";
              service = "dns";
              port = 53;
              protocol = "tcp";
            }
            {
              host = "iceberg";
              service = "dns";
              port = 53;
              protocol = "udp";
            }
            {
              host = "igloo";
              service = "http";
              port = 80;
              protocol = "tcp";
            }
            {
              host = "igloo";
              service = "https";
              port = 443;
              protocol = "tcp";
            }
            {
              host = "igloo";
              service = "postgres";
              port = 5432;
              protocol = "tcp";
            }
          ];
        in
        [
          all
          all
        ];
    };

    # Host and user paths, with the defaults (empty lists, null user) filled in.
    test-persist = {
      expr = lib.genAttrs [ "igloo" "iceberg" ] persistRules;
      expected = {
        igloo = lib.sort lib.lessThan [
          "d /persist/var/www 0755 root root -"
          "d /persist/var/lib/postgresql 0755 root root -"
          "f /persist/etc/machine-id 0600 root root -"
          "d /persist/home/tux/.ssh 0755 tux users -"
          "d /persist/home/tux/projects 0755 tux users -"
          "f /persist/home/tux/.bash_history 0600 tux users -"
        ];
        iceberg = lib.sort lib.lessThan [
          "f /persist/etc/machine-id 0600 root root -"
          "d /persist/home/alice/.ssh 0755 alice users -"
        ];
      };
    };

    # Backup targets from services, hosts and users become restic jobs, with
    # keepDaily defaulting to 7.
    test-backups = {
      expr = lib.genAttrs [ "igloo" "iceberg" ] (
        n: lib.mapAttrs (_: job: { inherit (job) paths pruneOpts; }) (host [ ] n).services.restic.backups
      );
      expected = {
        igloo = {
          postgres = {
            paths = [ "/var/lib/postgresql" ];
            pruneOpts = [ "--keep-daily 14" ];
          };
          tux-projects = {
            paths = [ "/home/tux/projects" ];
            pruneOpts = [ "--keep-daily 7" ];
          };
        };
        iceberg = {
          etc = {
            paths = [ "/etc/nixos" ];
            pruneOpts = [ "--keep-daily 7" ];
          };
        };
      };
    };

    # The tutorial's commands, in the order nix eval prints them.
    test-tutorial-commands = {
      expr = {
        iglooTcp = (host [ ] "igloo").networking.firewall.allowedTCPPorts;
        icebergPersist =
          lib.filter (r: builtins.match ".* /persist/.*" r != null)
            (host [ ] "iceberg").systemd.tmpfiles.rules;
        iglooBackups = lib.mapAttrs (_: job: job.pruneOpts) (host [ ] "igloo").services.restic.backups;
      };
      expected = {
        iglooTcp = [
          80
          443
          5432
        ];
        icebergPersist = [
          "f /persist/etc/machine-id 0600 root root -"
          "d /persist/home/alice/.ssh 0755 alice users -"
        ];
        iglooBackups = {
          postgres = [ "--keep-daily 14" ];
          tux-projects = [ "--keep-daily 7" ];
        };
      };
    };

    # The tutorial's "Add a service" next step: modules/node-exporter.nix.
    test-add-a-service = {
      expr =
        lib.sort lib.lessThan
          (host [
            (
              { den, ... }:
              {
                den.aspects.node-exporter = {
                  nixos.services.prometheus.exporters.node.enable = true;
                  servicePorts = {
                    service = "node-exporter";
                    port = 9100;
                  };
                };
                den.aspects.iceberg.includes = [ den.aspects.node-exporter ];
              }
            )
          ] "iceberg").networking.firewall.allowedTCPPorts;
      expected = [
        53
        9100
      ];
    };

    # The template's own nix-unit test (modules/type-tests.nix), run as is.
    test-shipped-type-test = (fleet [ ]).flake.tests.servicePorts.test-rejects-a-string-port;

    # A bad value fails as soon as its host is evaluated, even if nothing
    # reads it there.
    test-bad-value-fails-unread = {
      expr =
        (host [
          {
            den.aspects.igloo.servicePorts = {
              service = "ntp";
              port = "123";
            };
          }
        ] "igloo").networking.hostName;
      expectedError = {
        type = "ThrownError";
        msg = "den\\.attributes\\.servicePorts\\.\"igloo at host=igloo,system=x86_64-linux\"\\.port' is not of type";
      };
    };

    # Both hosts' toplevels evaluate to derivations.
    test-builds = {
      expr = map (n: lib.isDerivation (host [ ] n).system.build.toplevel) [
        "igloo"
        "iceberg"
      ];
      expected = [
        true
        true
      ];
    };

    # The flag adds a value whose port is a string. Den names the attribute,
    # the aspect that emitted it, its scope and the field.
    test-show-type-error = {
      expr =
        (host [ { typedAttributesDemo.showTypeError = true; } ] "iceberg")
        .networking.firewall.allowedTCPPorts;
      expectedError = {
        type = "ThrownError";
        msg = "den\\.attributes\\.servicePorts\\.\"dns-over-tls at host=iceberg,system=x86_64-linux\"\\.port' is not of type `16 bit unsigned integer";
      };
    };
  };
}
