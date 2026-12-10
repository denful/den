# Backed real-default tests for docs/src/content/docs/explanation/context-system.mdx.
{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;

  iglooOf = cfg: cfg.flake.nixosConfigurations.igloo.config;

  # Printed Example 1 verbatim (docs/src/content/docs/explanation/context-system.mdx).
  exampleForwarding =
    { den, ... }:
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo.users.tux.classes = [
        "user"
        "homeManager"
      ];

      den.ctx.host = {
        nixos.time.timeZone = "UTC";
        includes = [ den.batteries.hostname ];
      };
      den.ctx.user = {
        user.extraGroups = [ "wheel" ];
        homeManager.home.sessionVariables.EDITOR = "vim";
      };
    };

  # Printed Example 2 verbatim (docs/src/content/docs/explanation/context-system.mdx).
  exampleSilentDrops =
    { den, lib, ... }:
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.hosts.x86_64-linux.iceberg = { };

      den.ctx.default.nixos.environment.etc.from-ctx-default.text = "yes";

      den.ctx.host = {
        nixos.time.timeZone = "UTC";
        into.peer = { host }: map (peer: { inherit host peer; }) (lib.attrValues den.hosts.x86_64-linux);
        provides.user =
          { host, user }:
          {
            nixos.environment.etc.old-cross.text = host.name;
          };
      };
    };

  baseHost = {
    den.default.nixos.system.stateVersion = "25.11";
    den.default.homeManager.home.stateVersion = "25.11";
    den.hosts.x86_64-linux.igloo.users.tux.classes = [
      "user"
      "homeManager"
    ];
  };
in
{
  flake.tests.docs-context-system = {
    # Printed Example 1: forwards host/user class keys and includes without populating den.aspects.
    test-printed-example-forwarding =
      let
        cfg = evaluate [ exampleForwarding ];
        ig = iglooOf cfg;
      in
      {
        expr = {
          tz = ig.time.timeZone;
          hostName = ig.networking.hostName;
          wheel = builtins.elem "wheel" ig.users.users.tux.extraGroups;
          editor = ig.home-manager.users.tux.home.sessionVariables.EDITOR;
          hasAspectHost = cfg.den.aspects ? host;
          hasAspectUser = cfg.den.aspects ? user;
        };
        expected = {
          tz = "UTC";
          hostName = "igloo";
          wheel = true;
          editor = "vim";
          hasAspectHost = false;
          hasAspectUser = false;
        };
      };

    # Printed Example 2: den.ctx.default, into, and entity-kind provides.user drop silently while sibling nixos forwards.
    # Adds a peer-marker probe on den.schema.peer.includes only to observe whether `into.peer` resolved a `peer` scope;
    # test-custom-kind-includes-vs-class-keys below is the positive control showing the same probe fires under resolve.to "peer".
    test-printed-example-silent-drops =
      let
        cfg = evaluate [
          exampleSilentDrops
          (
            { den, ... }:
            {
              den.policies.peer-marker =
                { host, peer, ... }:
                [
                  (den.lib.policy.include.at host {
                    nixos.environment.etc.peer-seen.text = peer.name;
                  })
                ];
              den.schema.peer.includes = [ den.policies.peer-marker ];
            }
          )
        ];
        ig = iglooOf cfg;
      in
      {
        expr = {
          tz = ig.time.timeZone;
          inSchemaDefault = cfg.den.schema ? default;
          fromCtxDefault = ig.environment.etc ? from-ctx-default;
          oldCross = ig.environment.etc ? old-cross;
          peerSeen = ig.environment.etc ? peer-seen;
        };
        expected = {
          tz = "UTC";
          inSchemaDefault = true;
          fromCtxDefault = false;
          oldCross = false;
          peerSeen = false;
        };
      };

    # Custom kind resolved by resolve.to "peer": den.ctx.peer.includes forwards policies (also serving as positive
    # control for peer-marker above), while bare class keys on den.ctx.peer have no receiver and land nowhere.
    test-custom-kind-includes-vs-class-keys =
      let
        cfg = evaluate [
          (
            { den, lib, ... }:
            {
              den.default.nixos.system.stateVersion = "25.11";
              den.hosts.x86_64-linux.igloo = { };
              den.hosts.x86_64-linux.iceberg = { };

              den.policies.host-to-peers =
                { host, ... }:
                map (peer: den.lib.policy.resolve.to "peer" { inherit host peer; }) (
                  lib.filter (h: h.name != host.name) (lib.attrValues den.hosts.x86_64-linux)
                );
              den.policies.peer-marker =
                { host, peer, ... }:
                [
                  (den.lib.policy.include.at host {
                    nixos.environment.etc.peer-seen.text = peer.name;
                  })
                ];

              den.schema.host.includes = [ den.policies.host-to-peers ];
              den.ctx.peer = {
                includes = [ den.policies.peer-marker ];
                nixos.environment.etc.peer-class.text = "yes";
              };
            }
          )
        ];
        ig = iglooOf cfg;
      in
      {
        expr = {
          peerSeen = ig.environment.etc.peer-seen.text;
          peerClassLanded = ig.environment.etc ? peer-class;
        };
        expected = {
          peerSeen = "iceberg";
          peerClassLanded = false;
        };
      };

    # den.ctx.user.nixos follows Crossing Scopes: lands under transition defaults, stays in user scope after
    # acknowledged = true by default, and still delivers when the host explicitly opts in with user-aspects.
    test-ctx-user-host-class-transition-vs-ack =
      let
        run =
          {
            ack,
            optIn ? false,
          }:
          let
            cfg = evaluate [
              baseHost
              (
                { den, ... }:
                {
                  den.migrations.user-host-content.acknowledged = ack;
                  den.ctx.user.nixos.environment.etc.ctx-user-os.text = "yes";
                  den.aspects.igloo.includes = lib.optional optIn den.batteries.user-aspects;
                }
              )
            ];
          in
          (iglooOf cfg).environment.etc ? ctx-user-os;
      in
      {
        expr = {
          transition = run { ack = false; };
          acknowledged = run { ack = true; };
          acknowledgedOptIn = run {
            ack = true;
            optIn = true;
          };
        };
        expected = {
          transition = true;
          acknowledged = false;
          acknowledgedOptIn = true;
        };
      };

    # den.ctx.home forwards to den.schema.home.includes on standalone homes.
    test-ctx-home-standalone =
      let
        cfg = evaluate [
          (
            { den, ... }:
            {
              den.default.includes = [ den.batteries.define-user ];
              den.default.homeManager.home.stateVersion = "25.11";
              den.homes.x86_64-linux.tux = { };
              den.ctx.home.homeManager.home.sessionVariables.FROM_CTX_HOME = "yes";
            }
          )
        ];
      in
      {
        expr = cfg.flake.homeConfigurations.tux.config.home.sessionVariables.FROM_CTX_HOME;
        expected = "yes";
      };

    # Parametric functions inside den.ctx.<name>.includes, self-provides, and non-kind provides.to-users work.
    test-includes-parametric-and-provides =
      let
        cfg = evaluate [
          baseHost
          {
            den.ctx.host = {
              includes = [
                (
                  { host }:
                  {
                    nixos.environment.etc.fn-inc.text = host.name;
                  }
                )
              ];
              provides.host =
                { host }:
                {
                  nixos.environment.etc.self-prov.text = host.name;
                };
              provides.to-users.homeManager.home.sessionVariables.CTX_TO_USERS = "yes";
            };
          }
        ];
        ig = iglooOf cfg;
      in
      {
        expr = {
          fnInc = ig.environment.etc.fn-inc.text;
          selfProv = ig.environment.etc.self-prov.text;
          toUsers = ig.home-manager.users.tux.home.sessionVariables.CTX_TO_USERS;
        };
        expected = {
          fnInc = "igloo";
          selfProv = "igloo";
          toUsers = "yes";
        };
      };

    # Nested keys (den.ctx.host.extra and den.ctx.custom.sub), excludes on den.ctx.host, and den.lib.ctxApply absence.
    test-nested-excludes-and-ctx-apply-removed =
      let
        cfg = evaluate [
          baseHost
          (
            { den, ... }:
            {
              den.aspects.noise.nixos.environment.etc.noise.text = "x";
              den.aspects.igloo.includes = [ den.aspects.noise ];
              den.ctx.host = {
                extra.nixos.environment.etc.host-extra.text = "yes";
                excludes = [ den.aspects.noise ];
              };
              den.ctx.custom.sub.nixos.environment.etc.custom-sub.text = "yes";
            }
          )
        ];
        ig = iglooOf cfg;
      in
      {
        expr = {
          hostExtra = ig.environment.etc ? host-extra;
          customSub = ig.environment.etc ? custom-sub;
          siblingNotExcluded = ig.environment.etc ? noise;
          hasCtxApply = cfg.den.lib ? ctxApply;
        };
        expected = {
          hostExtra = false;
          customSub = false;
          siblingNotExcluded = true;
          hasCtxApply = false;
        };
      };
  };

  flake.tests.docs-context-system-nix-unit = {
    # Function-valued den.ctx.<name> fails with TypeError because ctxSubmodule is a plain submodule.
    test-function-valued-ctx-entry-fails =
      let
        cfg = evaluate [
          baseHost
          {
            den.ctx.host =
              { host }:
              {
                nixos.environment.etc.fn-direct.text = host.name;
              };
          }
        ];
      in
      {
        expectedError = {
          type = "TypeError";
          msg = "unexpected argument";
        };
        expr = (iglooOf cfg).environment.etc ? fn-direct;
      };
  };
}
