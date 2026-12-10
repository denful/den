# Values a user exposes up to its host: the host's own pipe decides their
# shape. With `withProvenance` there, every entry is { value; source; }, and an
# exposed value's source is the scope that exposed it; without it, every entry
# is bare. `collect` and `collectAll` in an exposing pipe are refused.
{ denTest, lib, ... }:
let
  # Alice exposes her paths with `exposeStages`; the host reads its pool, through
  # its own pipe when `hostStages` is given.
  setup =
    {
      exposeStages ? (pipe: [ pipe.expose ]),
      hostStages ? null,
      alicePaths ? [ ".ssh" ],
      hostPaths ? null,
    }:
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users = {
        alice = { };
        bob = { };
      };
      den.quirks.preserveHome.description = "Home directories to keep";
      den.aspects.alice.preserveHome = alicePaths;
      den.policies.expose-preserve-home =
        { user, ... }: [ (den.lib.policy.pipe.from "preserveHome" (exposeStages den.lib.policy.pipe)) ];
      den.schema.user.includes = [ den.policies.expose-preserve-home ];
      den.aspects.igloo = {
        nixos =
          { preserveHome, ... }:
          {
            options.preserved = lib.mkOption { type = lib.types.raw; };
            config.preserved = preserveHome;
          };
      }
      // lib.optionalAttrs (hostPaths != null) { preserveHome = hostPaths; };
      imports = lib.optional (hostStages != null) {
        den.policies.host-preserve =
          { host, ... }: [ (den.lib.policy.pipe.from "preserveHome" (hostStages den.lib.policy.pipe)) ];
        den.schema.host.includes = [ den.policies.host-preserve ];
      };
    };
  # A record's source has functions in it; keep only the entity names it binds.
  shape =
    e:
    if builtins.isAttrs e && e ? source && builtins.isAttrs e.source then
      {
        inherit (e) value;
        source = lib.filterAttrs (_: v: v != null) {
          host = e.source.host.name or null;
          user = e.source.user.name or null;
        };
      }
    else
      e;
  cell =
    args: outcome:
    denTest (
      { igloo, ... }:
      {
        imports = [ (setup args) ];
        expr = map shape igloo.preserved;
      }
      // outcome
    );
in
{
  flake.tests.expose-provenance = {
    # The per-user case: the host groups exposed paths by the user they came from.
    test-per-user-by-source = denTest (
      { igloo, ... }:
      {
        imports = [ (setup { hostStages = pipe: [ pipe.withProvenance ]; }) ];
        expr = lib.mapAttrs (_: es: map (e: e.value) es) (
          lib.groupBy (e: e.source.user.name) (builtins.filter (e: e.source ? user) igloo.preserved)
        );
        expected = {
          alice = [ ".ssh" ];
        };
      }
    );

    test-bare-expose-unchanged = cell { } { expected = [ ".ssh" ]; };

    # A user's withProvenance alone doesn't give the host records.
    test-user-provenance-alone-stays-bare = cell {
      exposeStages = pipe: [
        pipe.withProvenance
        pipe.expose
      ];
    } { expected = [ ".ssh" ]; };

    test-host-local-and-exposed-bare = cell { hostPaths = [ "/etc/host" ]; } {
      expected = [
        "/etc/host"
        ".ssh"
      ];
    };

    # Uniform records, each with its own source, none wrapped twice.
    test-host-local-and-exposed-with-provenance =
      cell
        {
          hostPaths = [ "/etc/host" ];
          hostStages = pipe: [ pipe.withProvenance ];
        }
        {
          expected = [
            {
              value = "/etc/host";
              source.host = "igloo";
            }
            {
              value = ".ssh";
              source = {
                host = "igloo";
                user = "alice";
              };
            }
          ];
        };

    # User data that merely looks like a provenance record passes through.
    test-record-shaped-data-untouched =
      cell
        {
          alicePaths = [
            {
              value = "x";
              source = "y";
            }
          ];
        }
        {
          expected = [
            {
              value = "x";
              source = "y";
            }
          ];
        };

    test-collect-in-expose-refused = denTest (
      { igloo, ... }:
      {
        imports = [
          (setup {
            exposeStages = pipe: [
              (pipe.collect ({ user, ... }: true))
              pipe.expose
            ];
          })
        ];
        expr = builtins.deepSeq igloo.preserved igloo.preserved;
        expectedError = {
          type = "ThrownError";
          msg = "`pipe.collect` in a pipe that exposes";
        };
      }
    );

    test-collect-all-in-expose-refused = denTest (
      { igloo, ... }:
      {
        imports = [
          (setup {
            exposeStages = pipe: [
              (pipe.collectAll ({ user, ... }: true))
              pipe.expose
            ];
          })
        ];
        expr = builtins.deepSeq igloo.preserved igloo.preserved;
        expectedError = {
          type = "ThrownError";
          msg = "`pipe.collectAll` in a pipe that exposes";
        };
      }
    );

    # A config-dependent value is resolved only where it's consumed, and still
    # keeps the scope that exposed it.
    test-config-dependent-exposed-with-provenance = denTest (
      { igloo, ... }:
      {
        imports = [
          (setup {
            alicePaths = [ ({ config, ... }: ".cfg") ];
            hostStages = pipe: [ pipe.withProvenance ];
          })
        ];
        expr = map shape igloo.preserved;
        expected = [
          {
            value = ".cfg";
            source = {
              host = "igloo";
              user = "alice";
            };
          }
        ];
      }
    );
    test-config-dependent-exposed-bare = denTest (
      { igloo, ... }:
      {
        imports = [
          (setup {
            alicePaths = [ ({ config, ... }: ".cfg") ];
          })
        ];
        expr = igloo.preserved;
        expected = [ ".cfg" ];
      }
    );
  };
}
