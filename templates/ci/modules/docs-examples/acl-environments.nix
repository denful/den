# Backs docs/src/content/docs/examples/access-control-and-environments.mdx. The files under
# _acl/ are the page's printed modules, verbatim. Cells evaluate them on den's
# real defaults (plain evalModules, no denTest) with the base the page tells
# the reader to keep: stateVersions and hardware.
{ inputs, lib, ... }:
let
  base = {
    den.default.nixos = {
      system.stateVersion = "25.11";
      boot.loader.grub.enable = false;
      fileSystems."/" = {
        device = "/dev/null";
        fsType = "auto";
      };
    };
    den.default.homeManager.home.stateVersion = "25.11";
  };
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        base
        ./_acl/acl-schema.nix
        ./_acl/acl-policies.nix
        ./_acl/fleet.nix
      ]
      ++ modules;
    }).config;
  try =
    v:
    let
      r = builtins.tryEval (builtins.deepSeq v v);
    in
    if r.success then r.value else "THREW";
  os = cfg: name: cfg.flake.nixosConfigurations.${name}.config;
  aclUsers = [
    "tux"
    "alice"
    "bob"
  ];
  accounts =
    c:
    lib.filterAttrs (n: _: builtins.elem n aclUsers) (
      lib.mapAttrs (_: u: lib.sort (a: b: a < b) u.extraGroups) c.users.users
    );
in
{
  flake.tests.docs-acl-environments = {
    test-result-table = {
      expr =
        let
          cfg = evaluate [ ];
        in
        {
          outputs = builtins.attrNames cfg.flake.nixosConfigurations;
          igloo = accounts (os cfg "igloo");
          iceberg = accounts (os cfg "iceberg");
        };
      expected = {
        outputs = [
          "iceberg"
          "igloo"
        ];
        igloo.tux = [
          "developers"
          "docker"
          "wheel"
        ];
        iceberg = {
          alice = [
            "developers"
            "docker"
          ];
          bob = [ ];
          tux = [
            "developers"
            "docker"
            "wheel"
          ];
        };
      };
    };

    test-environment-settings = {
      expr =
        let
          cfg = evaluate [ ];
        in
        map
          (h: {
            domain = (os cfg h).networking.domain;
            tz = (os cfg h).time.timeZone;
          })
          [
            "igloo"
            "iceberg"
          ];
      expected = [
        {
          domain = "example.com";
          tz = "UTC";
        }
        {
          domain = "dev.example.com";
          tz = "Europe/Berlin";
        }
      ];
    };

    test-acme-aspect = {
      expr =
        let
          cfg = evaluate [
            (
              { den, ... }:
              {
                den.aspects.acme.nixos =
                  { environment, ... }:
                  {
                    security.acme.certs.${environment.domain}.domain = "*.${environment.domain}";
                  };
                den.default.includes = [ den.aspects.acme ];
              }
            )
          ];
        in
        map (h: builtins.attrNames (os cfg h).security.acme.certs) [
          "igloo"
          "iceberg"
        ];
      expected = [
        [ "example.com" ]
        [ "dev.example.com" ]
      ];
    };

    test-environment-own-aspect-stays = {
      expr =
        (os (evaluate [ { den.aspects.dev.nixos.environment.etc.from-env.text = "x"; } ]) "iceberg")
        .environment.etc ? from-env;
      expected = false;
    };

    test-host-users-ignored = {
      expr =
        (os (evaluate [ { den.hosts.x86_64-linux.igloo.users.hand = { }; } ]) "igloo").users.users ? hand;
      expected = false;
    };

    test-login-users = {
      expr =
        let
          cfg = evaluate [
            ./_acl/login-users.nix
            (
              { den, ... }:
              {
                den.default.includes = [ den.aspects.wireshark ];
              }
            )
          ];
          inWireshark =
            h:
            lib.sort (a: b: a < b) (
              builtins.attrNames (
                lib.filterAttrs (_: u: builtins.elem "wireshark" u.extraGroups) (os cfg h).users.users
              )
            );
        in
        map inWireshark [
          "igloo"
          "iceberg"
        ];
      expected = [
        [ "tux" ]
        [
          "alice"
          "bob"
          "tux"
        ]
      ];
    };

    test-monitoring-quirk = {
      expr =
        map
          (
            stage:
            let
              cfg = evaluate [
                (
                  { den, ... }:
                  {
                    den.hosts.x86_64-linux.glacier.environment = "prod";
                    den.quirks.monitoring-targets.description = "Scrape targets";

                    den.aspects.node-exporter.monitoring-targets =
                      { environment, host, ... }:
                      {
                        inherit (host) name;
                        env = environment.name;
                      };
                    den.default.includes = [ den.aspects.node-exporter ];

                    den.policies.scrape =
                      { host, ... }:
                      [
                        (den.lib.policy.pipe.from "monitoring-targets" [
                          (den.lib.policy.pipe.${stage} ({ host, ... }: true))
                        ])
                      ];
                    den.aspects.igloo.includes = [ den.policies.scrape ];
                    den.aspects.igloo.nixos =
                      { monitoring-targets, ... }:
                      {
                        environment.etc.targets.text = builtins.toJSON (
                          lib.sort (a: b: a < b) (map (t: "${t.name}/${t.env}") monitoring-targets)
                        );
                      };
                  }
                )
              ];
            in
            builtins.fromJSON (os cfg "igloo").environment.etc.targets.text
          )
          [
            "collect"
            "collectAll"
          ];
      expected = [
        [
          "glacier/prod"
          "igloo/prod"
        ]
        [
          "glacier/prod"
          "iceberg/dev"
          "igloo/prod"
        ]
      ];
    };

    test-name-redeclared = {
      expr = try (
        (lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            (
              { den, lib, ... }:
              {
                options.reg = lib.mkOption {
                  type = lib.types.attrsOf (
                    den.lib.schema.mkInstanceType {
                      extraModules = [
                        (
                          { name, ... }:
                          {
                            options.name = lib.mkOption {
                              type = lib.types.str;
                              default = name;
                            };
                          }
                        )
                      ];
                    } den.schema.user
                  );
                  default = { };
                };
                config.reg.a = { };
              }
            )
          ];
        }).config.reg.a.name
      );
      expected = "THREW";
    };

    test-plain-submodule-closed = {
      expr = try (
        (lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            (
              { den, lib, ... }:
              {
                options.reg = lib.mkOption {
                  type = lib.types.attrsOf (lib.types.submodule { imports = [ den.schema.environment ]; });
                  default = { };
                };
                config.den.schema.environment.isEntity = true;
                config.reg.a.undeclared = "x";
              }
            )
          ];
        }).config.reg.a.undeclared
      );
      expected = "THREW";
    };

    # The oauth snippet, with the policies file's closure moved into reach.
    test-oauth-consumer = {
      expr =
        let
          config = evaluate [ { acl.groups.grafana-viewers.labels = [ "oauth-grant" ]; } ];
          inherit (config.acl) groups;
          closure =
            direct:
            map (g: g.key) (
              builtins.genericClosure {
                startSet = map (key: { inherit key; }) direct;
                operator =
                  { key }:
                  lib.mapAttrsToList (name: _: { key = name; }) (
                    lib.filterAttrs (_: g: lib.elem key g.members) groups
                  );
              }
            );
          oauthGroups = lib.filterAttrs (_: g: lib.elem "oauth-grant" g.labels) config.acl.groups;
          membersOf =
            group: lib.attrNames (lib.filterAttrs (_: u: lib.elem group (closure u.groups)) config.acl.users);
        in
        lib.mapAttrs (name: _: membersOf name) oauthGroups;
      expected = {
        grafana-viewers = [
          "alice"
          "bob"
          "tux"
        ];
      };
    };

    # With the transition defaults off, user-aspects still delivers the groups.
    test-result-table-acknowledged = {
      expr =
        let
          cfg = evaluate [ { den.migrations.user-host-content.acknowledged = true; } ];
        in
        {
          igloo = accounts (os cfg "igloo");
          iceberg = accounts (os cfg "iceberg");
        };
      expected = {
        igloo.tux = [
          "developers"
          "docker"
          "wheel"
        ];
        iceberg = {
          alice = [
            "developers"
            "docker"
          ];
          bob = [ ];
          tux = [
            "developers"
            "docker"
            "wheel"
          ];
        };
      };
    };

    # The roster uses the account name.
    test-login-users-renamed-account = {
      expr =
        let
          cfg = evaluate [
            ./_acl/login-users.nix
            (
              { den, ... }:
              {
                acl.users.tux.userName = "admin";
                den.default.includes = [ den.aspects.wireshark ];
              }
            )
          ];
        in
        lib.sort (a: b: a < b) (
          builtins.attrNames (
            lib.filterAttrs (_: u: builtins.elem "wireshark" u.extraGroups) (os cfg "igloo").users.users
          )
        );
      expected = [ "admin" ];
    };
  };
  flake.tests.docs-acl-environments-nix-unit = {
    # A hand-listed homeManager user is still resolved by the home-manager
    # battery, but it isn't an ACL record, so this recipe can't evaluate it.
    test-hand-listed-hm-user = {
      expr =
        let
          c = os (evaluate [
            { den.hosts.x86_64-linux.igloo.users.hand.classes = [ "homeManager" ]; }
          ]) "igloo";
        in
        c.users.users.hand.extraGroups;
      expectedError = {
        type = "EvalError";
        msg = "groups";
      };
    };

  };
}
