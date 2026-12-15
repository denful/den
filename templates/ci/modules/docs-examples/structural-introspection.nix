{ inputs, lib, ... }:
let
  evaluate =
    deps: modules:
    (lib.evalModules {
      specialArgs.inputs = deps;
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  host = cfg: name: cfg.flake.nixosConfigurations.${name}.config;
  reading =
    { den, ... }:
    {
      den.default.includes = [ den.batteries.define-user ];
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo.users.tux.classes = [
        "user"
        "homeManager"
      ];

      den.aspects.editor.homeManager.home.file."editor-marker".text = "enabled";
      den.aspects.tux.includes = [ den.aspects.editor ];

      den.aspects.igloo.nixos =
        { host, ... }:
        {
          environment.etc."editor-present".text = if host.hasAspect den.aspects.editor then "yes" else "no";
        };
      den.aspects.tux.homeManager =
        { host, user, ... }:
        {
          home.file."editor-query.json".text = builtins.toJSON {
            onHost = host.hasAspect den.aspects.editor;
            primary = user.hasAspect den.aspects.editor;
            onHomeManager = user.hasAspect.forClass "homeManager" den.aspects.editor;
            onAnyClass = user.hasAspect.forAnyClass den.aspects.editor;
          };
        };
    };
  replacing =
    { den, ... }:
    let
      inherit (den.lib.aspects.fx.constraints) substitute;
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };
      den.hosts.x86_64-linux.iceberg = { };

      den.aspects.old-backup.nixos.environment.etc."old-backup".text = "legacy";
      den.aspects.new-backup.nixos.environment.etc."new-backup".text = "current";

      den.aspects.bundle = {
        includes = [ den.aspects.old-backup ];
        meta.handleWith = substitute den.aspects.old-backup den.aspects.new-backup;
      };

      den.aspects.igloo.includes = [ den.aspects.bundle ];
      den.aspects.iceberg.includes = [ den.aspects.old-backup ];
    };
  read =
    modules:
    let
      cfg = evaluate { inherit (inputs) den nixpkgs home-manager; } ([ reading ] ++ modules);
      igloo = host cfg "igloo";
      files = igloo.home-manager.users.tux.home.file;
      registry = cfg.den.hosts.x86_64-linux.igloo;
    in
    {
      registry = registry.hasAspect cfg.den.aspects.editor;
      editorListed = lib.any (node: node.isNamed && node.identity == "editor") registry.aspects;
      os = igloo.environment.etc.editor-present.text;
      marker = files.editor-marker.text or null;
      query = builtins.fromJSON files."editor-query.json".text;
    };
  backups =
    modules:
    let
      cfg = evaluate { inherit (inputs) den nixpkgs; } ([ replacing ] ++ modules);
    in
    map
      (
        name:
        let
          inherit ((host cfg name).environment) etc;
        in
        {
          old = etc.old-backup.text or null;
          new = etc.new-backup.text or null;
        }
      )
      [
        "igloo"
        "iceberg"
      ];
  orderedIncludes =
    order:
    { den, ... }:
    {
      den.aspects.bundle.includes = lib.mkForce [ ];
      den.aspects.other.includes = [ den.aspects.old-backup ];
      den.aspects.wrapper.includes = [ den.aspects.bundle ];
      den.aspects.igloo.includes = lib.mkForce (map (name: den.aspects.${name}) order);
    };
  wrappedGlobal =
    constructor: owner:
    backups [
      (
        { den, ... }:
        let
          inherit (den.lib.aspects.fx.constraints) exclude substitute;
          inherit (den.aspects) old-backup new-backup;
        in
        {
          den.aspects.bundle.includes = lib.mkForce [ ];
          den.aspects.bundle.meta.handleWith = lib.mkForce (
            if constructor == "exclude" then
              exclude.global old-backup
            else
              substitute.global old-backup new-backup
          );
          den.aspects.wrapper.includes = [ den.aspects.bundle ];
          den.aspects.igloo.includes = lib.mkForce (
            lib.optional (owner == "igloo") den.aspects.wrapper ++ [ old-backup ]
          );
          den.aspects.iceberg.includes = lib.mkForce (
            lib.optional (owner == "iceberg") den.aspects.wrapper ++ [ old-backup ]
          );
        }
      )
    ];
  filterFrom =
    owner: filterKind:
    {
      instance ? false,
      defaultDelivery ? false,
    }:
    let
      cfg = evaluate { inherit (inputs) den nixpkgs home-manager; } [
        (
          { den, ... }:
          let
            inherit (den.lib.aspects.fx.constraints) filterBy;
            filter = if filterKind == "global" then filterBy.global else filterBy;
            dropMarkers = filter (aspect: !(lib.hasPrefix "filter-marker-" (aspect.name or "")));
          in
          {
            den.default.includes = [
              den.batteries.define-user
            ]
            ++ lib.optional defaultDelivery den.aspects.filter-marker-host;
            den.default.nixos.system.stateVersion = "25.11";
            den.default.homeManager.home.stateVersion = "25.11";
            den.schema.user.classes = [
              "user"
              "homeManager"
            ];
            den.hosts.x86_64-linux.iceberg.users.tux = { };
            den.hosts.x86_64-linux.igloo.users.tux = { };

            den.aspects.filter-marker-host.nixos.environment.etc."filter-marker".text = "host";
            den.aspects.filter-marker-user.homeManager.home.file."filter-marker".text = "user";
            den.aspects.tux.includes = [ den.aspects.filter-marker-user ];
            imports = [
              {
                den.aspects.iceberg.includes = [ den.aspects.filter-marker-host ];
                den.aspects.igloo.includes = [ den.aspects.filter-marker-host ];
              }
              (lib.mkIf (filterKind != "none" && !instance) {
                den.aspects.${owner}.meta.handleWith = dropMarkers;
              })
              (lib.mkIf instance {
                den.aspects.filter-marker-instance.nixos.environment.etc."instance-marker".text = "instance";
                den.aspects.drop-markers.meta.handleWith = dropMarkers;
                den.hosts.x86_64-linux.${owner}.includes =
                  lib.optional (filterKind != "none") den.aspects.drop-markers
                  ++ [ den.aspects.filter-marker-instance ];
              })
            ];
          }
        )
      ];
      markers =
        name:
        let
          os = host cfg name;
          hm = os.home-manager.users.tux;
        in
        {
          host = os.environment.etc.filter-marker.text or null;
          user = hm.home.file.filter-marker.text or null;
        }
        // lib.optionalAttrs instance {
          later = os.environment.etc.instance-marker.text or null;
        };
    in
    lib.genAttrs [ "iceberg" "igloo" ] markers;
  keptMarkers = {
    host = "host";
    user = "user";
  };
  removedMarkers = {
    host = null;
    user = null;
  };
  cyclicIncludes =
    useRegistry:
    let
      cfg = evaluate { inherit (inputs) den nixpkgs home-manager; } [
        reading
        (
          { den, ... }:
          {
            den.aspects.flag.nixos.environment.etc.flag.text = "yes";
            den.aspects.broken =
              { host, ... }:
              {
                includes = lib.optional ((if useRegistry then den.hosts.x86_64-linux.igloo else host).hasAspect
                  den.aspects.editor
                ) den.aspects.flag;
              };
            den.aspects.igloo.includes = [ den.aspects.broken ];
          }
        )
      ];
    in
    (host cfg "igloo").environment.etc ? flag;

  # "What present means": an aspect that only contributes quirk data.
  quirkOnly =
    extra:
    let
      cfg = evaluate { inherit (inputs) den nixpkgs; } [
        (
          { den, ... }:
          {
            den.migrations.user-host-content.acknowledged = true;
            den.default.includes = [ den.batteries.define-user ];
            den.default.nixos.system.stateVersion = "25.11";
            den.hosts.x86_64-linux.igloo.users.tux = { };
            den.attributes.ports.description = "Ports to open";
            den.aspects.ssh-port.ports = [ 22 ];
            den.aspects.tux.includes = [ den.aspects.ssh-port ];
            den.aspects.igloo.nixos =
              { host, ... }:
              {
                environment.etc."ssh-port-present".text =
                  if host.hasAspect den.aspects.ssh-port then "yes" else "no";
              };
            den.aspects.tux.user =
              { user, ... }:
              {
                description = if user.hasAspect den.aspects.ssh-port then "yes" else "no";
              };
          }
        )
        extra
      ];
      igloo = host cfg "igloo";
    in
    {
      onUser = igloo.users.users.tux.description;
      onHost = igloo.environment.etc."ssh-port-present".text;
    };
in
{
  flake.tests.docs-structural-introspection = {
    # A quirk-only aspect counts in the entity whose scope emits it (tux),
    # not in the host it is exposed to; a host with user-aspects counts it
    # too. Needs den's quirk-only hasAspect fix (#873).
    test-quirk-only-aspect-presence = {
      expr = {
        emitting = quirkOnly { };
        exposed = quirkOnly (
          { den, ... }:
          {
            den.policies.share-ports =
              { user, ... }:
              [
                (den.lib.policy.pipe.from "ports" [ den.lib.policy.pipe.expose ])
              ];
            den.schema.user.includes = [ den.policies.share-ports ];
          }
        );
        userAspects = quirkOnly (
          { den, ... }:
          {
            den.aspects.igloo.includes = [ den.batteries.user-aspects ];
          }
        );
      };
      expected = {
        emitting = {
          onUser = "yes";
          onHost = "no";
        };
        exposed = {
          onUser = "yes";
          onHost = "no";
        };
        userAspects = {
          onUser = "yes";
          onHost = "yes";
        };
      };
    };
    test-registry-and-delivery = {
      expr = read [ ];
      expected = {
        registry = true;
        editorListed = true;
        os = "no";
        marker = "enabled";
        query = {
          onHost = false;
          primary = false;
          onHomeManager = true;
          onAnyClass = true;
        };
      };
    };

    test-no-editor = {
      expr = read [ { den.aspects.tux.includes = lib.mkForce [ ]; } ];
      expected = {
        registry = false;
        editorListed = false;
        os = "no";
        marker = null;
        query = {
          onHost = false;
          primary = false;
          onHomeManager = false;
          onAnyClass = false;
        };
      };
    };

    test-host-delivery-is-present = {
      expr =
        let
          observed = read [
            (
              { den, ... }:
              {
                den.aspects.editor.nixos.environment.etc.editor-actual.text = "yes";
                den.aspects.igloo.includes = [ den.aspects.editor ];
              }
            )
          ];
        in
        {
          inherit (observed) os;
          inherit (observed.query) onHost;
        };
      expected = {
        os = "yes";
        onHost = true;
      };
    };

    test-substitution-under-bundle = {
      expr = backups [ ];
      expected = [
        {
          old = null;
          new = "current";
        }
        {
          old = "legacy";
          new = null;
        }
      ];
    };

    test-without-substitution = {
      expr = backups [ { den.aspects.bundle.meta.handleWith = lib.mkForce null; } ];
      expected = lib.replicate 2 {
        old = "legacy";
        new = null;
      };
    };
    test-substitution-follows-registration-order = {
      expr = map (order: builtins.head (backups [ (orderedIncludes order) ])) [
        [
          "bundle"
          "other"
        ]
        [
          "other"
          "bundle"
        ]
        [
          "wrapper"
          "other"
        ]
      ];
      expected = [
        {
          old = null;
          new = "current";
        }
        {
          old = "legacy";
          new = null;
        }
        {
          old = "legacy";
          new = null;
        }
      ];
    };

    test-earlier-sibling-keeps-backup-without-replacement = {
      expr = builtins.head (backups [
        (
          { den, ... }:
          {
            den.aspects.igloo.includes = lib.mkForce [
              den.aspects.old-backup
              den.aspects.bundle
            ];
          }
        )
      ]);
      expected = {
        old = "legacy";
        new = null;
      };
    };

    test-global-exclude-crosses-include-chain-only = {
      expr = map (wrappedGlobal "exclude") [
        "igloo"
        "iceberg"
      ];
      expected = [
        [
          {
            old = null;
            new = null;
          }
          {
            old = "legacy";
            new = null;
          }
        ]
        [
          {
            old = "legacy";
            new = null;
          }
          {
            old = null;
            new = null;
          }
        ]
      ];
    };

    test-global-substitute-crosses-include-chain-only = {
      expr = map (wrappedGlobal "substitute") [
        "igloo"
        "iceberg"
      ];
      expected = [
        [
          {
            old = null;
            new = "current";
          }
          {
            old = "legacy";
            new = null;
          }
        ]
        [
          {
            old = "legacy";
            new = null;
          }
          {
            old = null;
            new = "current";
          }
        ]
      ];
    };

    test-instance-included-filter-reaches-later-includes = {
      expr = map (kind: filterFrom "iceberg" kind { instance = true; }) [
        "none"
        "plain"
        "global"
      ];
      expected =
        let
          sibling = keptMarkers // {
            later = null;
          };
        in
        [
          {
            iceberg = keptMarkers // {
              later = "instance";
            };
            igloo = sibling;
          }
          {
            iceberg = keptMarkers // {
              later = null;
            };
            igloo = sibling;
          }
          {
            iceberg = keptMarkers // {
              later = null;
              user = null;
            };
            igloo = sibling;
          }
        ];
    };

    test-plain-filter-keeps-default-marker-delivered-by-user = {
      expr = filterFrom "iceberg" "plain" { defaultDelivery = true; };
      expected = {
        iceberg = keptMarkers;
        igloo = keptMarkers;
      };
    };

    test-filter-marker-control = {
      expr = filterFrom "iceberg" "none" { };
      expected = {
        iceberg = keptMarkers;
        igloo = keptMarkers;
      };
    };

    test-plain-filter-stays-in-host-scope = {
      expr = map (owner: filterFrom owner "plain" { }) [
        "iceberg"
        "igloo"
      ];
      expected = [
        {
          iceberg = keptMarkers // {
            host = null;
          };
          igloo = keptMarkers;
        }
        {
          iceberg = keptMarkers;
          igloo = keptMarkers // {
            host = null;
          };
        }
      ];
    };

    test-global-filter-stays-in-host-scope = {
      expr = map (owner: filterFrom owner "global" { }) [
        "iceberg"
        "igloo"
      ];
      expected = [
        {
          iceberg = removedMarkers;
          igloo = keptMarkers;
        }
        {
          iceberg = keptMarkers;
          igloo = removedMarkers;
        }
      ];
    };
  };

  flake.tests.docs-structural-introspection-nix-unit = {
    test-registry-query-cycles-in-includes = {
      expr = cyclicIncludes true;
      expectedError.msg = "infinite recursion encountered";
    };
    test-walk-query-cycles-in-includes = {
      expr = cyclicIncludes false;
      expectedError.msg = "infinite recursion encountered";
    };
  };
}
