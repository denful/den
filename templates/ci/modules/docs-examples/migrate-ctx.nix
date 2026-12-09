# Examples and shim-behaviour checks for docs/src/content/docs/legacy/migrating-from-den-ctx.mdx.
{ denTest, lib, ... }:
{
  flake.tests.docs-migrate-ctx = {
    # Step 1 (compat shim): flat den.ctx.<kind> forwards to den.schema.<kind>.includes.
    test-shim-forwards-host = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.ctx.host.nixos.time.timeZone = "UTC";

        expr = igloo.time.timeZone;
        expected = "UTC";
      }
    );

    # Step 1 (migrated): define an aspect in den.aspects and activate it on den.schema.<kind>.includes.
    test-step1-aspect-and-schema-include = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };

        den.aspects.base-timezone =
          { host, ... }:
          {
            nixos.time.timeZone = "UTC";
          };
        den.schema.host.includes = [ den.aspects.base-timezone ];

        expr = igloo.time.timeZone;
        expected = "UTC";
      }
    );

    # Step 1 (den.ctx.default caveat): den.ctx.default forwards to den.schema.default.includes,
    # which is not walked for hosts; den.default is what applies to host, user and home.
    test-step1-den-default-replaces-ctx-default = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };

        den.ctx.default.nixos.environment.variables.FROM_CTX_DEFAULT = "yes";
        den.default.nixos.environment.variables.FROM_DEN_DEFAULT = "yes";

        expr = {
          ctxDefaultApplied = igloo.environment.variables ? FROM_CTX_DEFAULT;
          denDefaultApplied = igloo.environment.variables.FROM_DEN_DEFAULT or null;
        };
        expected = {
          ctxDefaultApplied = false;
          denDefaultApplied = "yes";
        };
      }
    );

    # Step 2: den.schema.<kind>.includes replaces den.ctx.<kind>.includes.
    test-step2-schema-includes = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.host.includes = [ den.batteries.hostname ];

        expr = igloo.networking.hostName;
        expected = "igloo";
      }
    );

    # Step 3 (shim caveat): den.ctx.<kind>.into is accepted by the shim option and silently stripped,
    # while sibling class settings on den.ctx.host still forward (positive control).
    test-shim-into-silently-ignored = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg.users.tux = { };

        den.ctx.host = {
          nixos.time.timeZone = "UTC";
          into.peer = { host }: map (peer: { inherit host peer; }) (lib.attrValues den.hosts.x86_64-linux);
        };
        den.policies.peer-marker =
          { host, peer, ... }:
          [
            (den.lib.policy.include.at host {
              nixos.environment.variables.PEER_SEEN = peer.name;
            })
          ];
        den.schema.peer.includes = [ den.policies.peer-marker ];

        expr = {
          hostForwarded = igloo.time.timeZone;
          peerSeen = igloo.environment.variables ? PEER_SEEN;
        };
        expected = {
          hostForwarded = "UTC";
          peerSeen = false;
        };
      }
    );

    # Nested den.ctx.<a>.<b> caveat: parsed as nested aspect `b` under den.schema.<a>.includes
    # without an error, and never walked, whether or not `<a>` is a resolved scope kind.
    test-shim-nested-ctx-silently-dropped = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.ctx.custom.sub.nixos.environment.variables.FROM_NESTED_CTX = "yes";
        den.ctx.host.extra.nixos.environment.variables.FROM_NESTED_HOST_CTX = "yes";

        expr = {
          custom = igloo.environment.variables ? FROM_NESTED_CTX;
          host = igloo.environment.variables ? FROM_NESTED_HOST_CTX;
        };
        expected = {
          custom = false;
          host = false;
        };
      }
    );

    # Cross-provider caveat: an entity-kind target (provides.user) is not called,
    # while a non-kind target (provides.to-users) still runs through the shim.
    test-shim-cross-provide-kind-vs-to-users = denTest (
      { den, tuxHm, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.ctx.host.provides.user.homeManager.home.sessionVariables.FROM_KIND = "yes";
        den.ctx.host.provides.to-users.homeManager.home.sessionVariables.FROM_TO_USERS = "yes";

        expr = {
          kind = tuxHm.home.sessionVariables ? FROM_KIND;
          toUsers = tuxHm.home.sessionVariables.FROM_TO_USERS or null;
        };
        expected = {
          kind = false;
          toUsers = "yes";
        };
      }
    );

    # Step 3 (migrated): custom transition uses den.policies + den.schema.<kind>.includes.
    # resolve.to chooses the target scope kind ("peer"), and include.at delivers host config back to host.
    test-step3-custom-policy-with-resolve-to = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg.users.tux = { };

        den.policies.host-to-peers =
          { host, ... }:
          map (peer: den.lib.policy.resolve.to "peer" { inherit host peer; }) (
            lib.filter (h: h.hostName != host.hostName) (lib.attrValues den.hosts.x86_64-linux)
          );
        den.policies.peer-extra-hosts =
          { host, peer, ... }:
          [
            (den.lib.policy.include.at host {
              nixos.networking.extraHosts = "10.0.0.2 ${peer.hostName}";
            })
          ];

        den.schema.host.includes = [ den.policies.host-to-peers ];
        den.schema.peer.includes = [ den.policies.peer-extra-hosts ];

        expr = igloo.networking.extraHosts;
        expected = "10.0.0.2 iceberg";
      }
    );

    # Step 4 (positive control): aspect is applied and sentinel meta.adapter is never called.
    test-step4-meta-adapter-ignored-control = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };

        den.aspects.debug-tools = {
          meta.adapter = _: _: throw "adapter was called";
          nixos.environment.variables.DEBUG_TOOLS = "1";
        };
        den.schema.host.includes = [ den.aspects.debug-tools ];

        expr = igloo.environment.variables.DEBUG_TOOLS;
        expected = "1";
      }
    );

    # Step 4 (migrated): excludes removes an included aspect from the host.
    test-step4-excludes-replaces-adapter = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };

        den.aspects.debug-tools = {
          meta.adapter = _: _: throw "adapter was called";
          nixos.environment.variables.DEBUG_TOOLS = "1";
        };
        den.schema.host.includes = [ den.aspects.debug-tools ];
        den.aspects.igloo.excludes = [ den.aspects.debug-tools ];

        expr = igloo.environment.variables ? DEBUG_TOOLS;
        expected = false;
      }
    );

    # Step 5: den.lib.ctxApply is removed; den.lib.resolveEntity resolves an entity kind directly.
    test-step5-resolve-entity-replaces-ctx-apply = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.nixos.time.timeZone = "UTC";

        expr =
          let
            resolved = den.lib.resolveEntity "host" {
              host = den.hosts.x86_64-linux.igloo;
            };
            mod = den.lib.aspects.resolve "nixos" resolved;
          in
          {
            hasCtxApply = den.lib ? ctxApply;
            entityKind = resolved.__entityKind;
            hasImports = builtins.isList mod.imports && mod.imports != [ ];
          };
        expected = {
          hasCtxApply = false;
          entityKind = "host";
          hasImports = true;
        };
      }
    );
  };
}
