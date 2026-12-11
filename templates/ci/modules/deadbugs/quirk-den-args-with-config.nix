# A quirk value naming Den args and `config` gets the Den args from the scope
# that emitted it; only `config` waits for the consumer.
{ denTest, lib, ... }:
let
  inherit (lib) mkOption types;
  sees = {
    options.hostSees = mkOption { type = types.raw; };
  };
in
{
  flake.tests.quirk-den-args-with-config = {
    test-user-and-config-at-user-scope = denTest (
      { den, tuxHm, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.quirks.q.description = "probe";
        den.aspects.tux.q = { user, config, ... }: "${user.name}:${toString (config ? home)}";
        den.aspects.tux.homeManager =
          { q, ... }:
          {
            options.userSees = mkOption { type = types.raw; };
            config.userSees = q;
          };
        expr = tuxHm.userSees;
        expected = [ "tux:1" ];
      }
    );

    test-user-and-config-exposed-to-host = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.quirks.q.description = "probe";
        den.aspects.tux.q = { user, config, ... }: "${user.name}:${config.home.username}";
        den.policies.ex = { user, ... }: [ (den.lib.policy.pipe.from "q" [ den.lib.policy.pipe.expose ]) ];
        den.schema.user.includes = [ den.policies.ex ];
        den.aspects.igloo.nixos = { q, ... }: sees // { config.hostSees = q; };
        expr = igloo.hostSees;
        expected = [ "tux:tux" ];
      }
    );

    test-host-and-config-from-user-scope = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.quirks.q.description = "probe";
        den.aspects.tux.q =
          {
            host,
            user,
            config,
            ...
          }:
          "${host.name}/${user.name}";
        den.policies.ex = { user, ... }: [ (den.lib.policy.pipe.from "q" [ den.lib.policy.pipe.expose ]) ];
        den.schema.user.includes = [ den.policies.ex ];
        den.aspects.igloo.nixos = { q, ... }: sees // { config.hostSees = q; };
        expr = igloo.hostSees;
        expected = [ "igloo/tux" ];
      }
    );

    # Collected from another host, a value reading `host` gets the host that
    # emitted it, not the collecting one.
    test-cross-host-keeps-emitting-host = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg.users.alice = { };
        den.quirks.q.description = "probe";
        den.policies.peers =
          { host, ... }:
          [ (den.lib.policy.pipe.from "q" [ (den.lib.policy.pipe.collectAll ({ host, ... }: true)) ]) ];
        den.schema.host.includes = [ den.policies.peers ];
        den.aspects.iceberg = {
          q = { host, config, ... }: "${host.name}:${config.networking.hostName}";
          nixos.networking.hostName = "iceberg-cfg";
        };
        den.aspects.igloo = {
          q = { host, config, ... }: "${host.name}:${config.networking.hostName}";
          nixos =
            { q, ... }:
            sees
            // {
              config.hostSees = lib.sort (a: b: a < b) q;
              config.networking.hostName = "igloo-cfg";
            };
        };
        expr = igloo.hostSees;
        expected = [
          "iceberg:iceberg-cfg"
          "igloo:igloo-cfg"
        ];
      }
    );

    test-den-arg-not-bound-at-emitting-scope = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.quirks.q.description = "probe";
        den.aspects.hostval.q = { user, ... }: user.name;
        den.aspects.igloo = {
          includes = [ den.aspects.hostval ];
          nixos = { q, ... }: sees // { config.hostSees = q; };
        };
        expr = igloo.hostSees;
        expectedError = {
          type = "ThrownError";
          msg = "quirk 'q' value from .* at .* needs 'user', which isn't bound there";
        };
      }
    );
  };
}
