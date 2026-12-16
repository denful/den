# A quirk value reading `config` on a standalone home bound to a host
# (`tux@igloo`) saw an empty config: the value named its producer `tux@igloo`,
# the home's module named itself `tux`, so the value was taken as another
# member's and read from an owner config a standalone home doesn't have. It now
# sees the home's own Home Manager config, as on a plain standalone home.
# Embedded homes and several users on one host keep their own identities.
{ denTest, lib, ... }:
let
  common =
    { den, ... }:
    {
      den.default.homeManager.home.stateVersion = "25.11";
      den.default.includes = [ den.batteries.define-user ];
      den.attributes.q.description = "probe";
      den.aspects.tux.q = { config, ... }: [ "user-${config.home.username}" ];
      den.aspects.alice.q = { config, ... }: [ "user-${config.home.username}" ];
      den.aspects.tux.homeManager =
        { q, lib, ... }:
        {
          home.sessionVariables.Q = lib.concatStringsSep "," q;
        };
      den.aspects.alice.homeManager =
        { q, lib, ... }:
        {
          home.sessionVariables.Q = lib.concatStringsSep "," q;
        };
    };
  homeQ =
    config: name: config.flake.homeConfigurations.${name}.config.home.sessionVariables.Q or null;
  # A standalone `tux@igloo` and the `tux` embedded in igloo, in one flake, with
  # different config markers: each value must read its own producer's config.
  bothHomes =
    {
      hostCollectsHomes ? false,
      userCollectsHomes ? false,
      readerArg ? false,
    }:
    expected:
    denTest (
      {
        den,
        config,
        igloo,
        tuxHm,
        ...
      }:
      {
        den.default.homeManager.home.stateVersion = "25.11";
        den.default.includes = [ den.batteries.define-user ];
        den.attributes.q.description = "probe";
        den.aspects.hval = {
          homeManager.home.sessionVariables.WHO = "standalone";
          q =
            if readerArg then
              { config, pkgs, ... }:
              [ "from-home:${pkgs.hello.pname}:${config.home.sessionVariables.WHO or "unset"}" ]
            else
              { config, ... }: [ "from-home:${config.home.sessionVariables.WHO or "unset"}" ];
        };
        den.aspects.uval = {
          homeManager.home.sessionVariables.WHO = "embedded";
          q = { config, ... }: [ "from-user:${config.home.sessionVariables.WHO or "unset"}" ];
        };
        den.policies.host-collect =
          {
            host,
            user ? null,
            ...
          }:
          lib.optional (hostCollectsHomes && user == null) (
            den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.collectAll ({ home, ... }: true)) ]
          );
        den.policies.user-collect =
          { user, ... }:
          lib.optional userCollectsHomes (
            den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.collectAll ({ home, ... }: true)) ]
          );
        den.schema.home.includes = [ den.aspects.hval ];
        den.schema.user.includes = [
          den.aspects.uval
          den.policies.user-collect
        ];
        den.schema.host.includes = [ den.policies.host-collect ];
        den.aspects.tux.homeManager =
          { q, lib, ... }:
          {
            home.sessionVariables.Q = lib.concatStringsSep "," (lib.sort (a: b: a < b) q);
          };
        den.aspects.igloo.nixos =
          {
            q ? [ ],
            lib,
            ...
          }:
          {
            options.seen = lib.mkOption { type = lib.types.raw; };
            config.seen = q;
          };
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.homes.x86_64-linux."tux@igloo" = { };
        expr = {
          standalone = config.flake.homeConfigurations."tux@igloo".config.home.sessionVariables.Q or null;
          embedded = tuxHm.home.sessionVariables.Q or null;
          host = igloo.seen;
        };
        inherit expected;
      }
    );
in
{
  flake.tests.hostbound-home-quirk-config = {
    test-plain-standalone-home = denTest (
      { config, ... }:
      {
        imports = [ common ];
        den.homes.x86_64-linux.tux = { };
        expr = homeQ config "tux";
        expected = "user-tux";
      }
    );

    test-host-bound-standalone-home = denTest (
      { config, ... }:
      {
        imports = [ common ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.homes.x86_64-linux."tux@igloo" = { };
        expr = homeQ config "tux@igloo";
        expected = "user-tux";
      }
    );

    # A user's home embedded in its host, unchanged.
    test-embedded-home = denTest (
      { tuxHm, ... }:
      {
        imports = [ common ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        expr = tuxHm.home.sessionVariables.Q or null;
        expected = "user-tux";
      }
    );

    # Two users on one host each read their own config, and the host collecting
    # both still tells them apart.
    test-two-users-on-one-host = denTest (
      { den, igloo, ... }:
      {
        imports = [ common ];
        den.hosts.x86_64-linux.igloo.users = {
          tux = { };
          alice = { };
        };
        den.policies.collect =
          {
            host,
            user ? null,
            ...
          }:
          lib.optional (user == null) (
            den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.collectAll ({ user, ... }: true)) ]
          );
        den.schema.host.includes = [ den.policies.collect ];
        den.aspects.igloo.nixos =
          { q, lib, ... }:
          {
            options.seen = lib.mkOption { type = lib.types.raw; };
            config.seen = lib.sort (a: b: a < b) q;
          };
        expr = {
          tux = igloo.home-manager.users.tux.home.sessionVariables.Q or null;
          alice = igloo.home-manager.users.alice.home.sessionVariables.Q or null;
          host = igloo.seen;
        };
        expected = {
          tux = "user-tux";
          alice = "user-alice";
          host = [
            "user-alice"
            "user-tux"
          ];
        };
      }
    );

    # A value emitted at the home's own scope (through the home schema) reads a
    # field only this home's config sets: it's the home's config, not an empty
    # one (on main: "unset").
    test-home-scope-value-reads-this-home = denTest (
      { den, config, ... }:
      {
        imports = [ common ];
        den.aspects.hval.q = { config, ... }: [ "who:${config.home.sessionVariables.WHO or "unset"}" ];
        den.schema.home.includes = [ den.aspects.hval ];
        den.aspects.tux.homeManager.home.sessionVariables.WHO = "this-home";
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.homes.x86_64-linux."tux@igloo" = { };
        expr = lib.filter (v: lib.hasPrefix "who:" v) (lib.splitString "," (homeQ config "tux@igloo"));
        expected = [ "who:this-home" ];
      }
    );

    # The standalone home and the embedded one keep apart.
    test-standalone-and-embedded-homes = bothHomes { } {
      standalone = "from-home:standalone";
      embedded = "from-user:embedded";
      host = [ ];
    };
    # The strongest routes from a home into the host and the embedded user: a
    # collected home value carries the standalone home's config.
    test-host-collects-standalone-home = bothHomes { hostCollectsHomes = true; } {
      standalone = "from-home:standalone";
      embedded = "from-user:embedded";
      host = [ "from-home:standalone" ];
    };
    test-embedded-user-collects-standalone-home = bothHomes { userCollectsHomes = true; } {
      standalone = "from-home:standalone";
      embedded = "from-home:standalone,from-user:embedded";
      host = [ ];
    };
    # A home value needing an argument only its reader has stays deferred and is
    # matched to its own home exactly.
    test-reader-argument-value-on-standalone-home = bothHomes { readerArg = true; } {
      standalone = "from-home:hello:standalone";
      embedded = "from-user:embedded";
      host = [ ];
    };
  };
}
