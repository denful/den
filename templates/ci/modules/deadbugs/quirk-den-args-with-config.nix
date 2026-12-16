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
        den.attributes.q.description = "probe";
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
        den.attributes.q.description = "probe";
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
        den.attributes.q.description = "probe";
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
        den.attributes.q.description = "probe";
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
        den.attributes.q.description = "probe";
        den.aspects.hostval.q = { user, ... }: user.name;
        den.aspects.igloo = {
          includes = [ den.aspects.hostval ];
          nixos = { q, ... }: sees // { config.hostSees = q; };
        };
        expr = igloo.hostSees;
        expectedError = {
          type = "ThrownError";
          msg = "den\\.attributes\\.q \\(emitted by .* at .*\\) needs 'user', which isn't bound there";
        };
      }
    );

    # A host's `resolve` enrichment is inherited by its users, so a user's value
    # reading it binds the same value where it's emitted.
    test-inherited-enrichment = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe";
        den.policies.hostnet = { host, ... }: [ (den.lib.policy.resolve { networks = "host-net"; }) ];
        den.policies.ex = { user, ... }: [ (den.lib.policy.pipe.from "q" [ den.lib.policy.pipe.expose ]) ];
        den.schema.host.includes = [ den.policies.hostnet ];
        den.schema.user.includes = [ den.policies.ex ];
        den.aspects.tux.q = { networks, config, ... }: "got:${networks}";
        den.aspects.igloo.nixos = { q, ... }: sees // { config.hostSees = q; };
        expr = igloo.hostSees;
        expected = [ "got:host-net" ];
      }
    );

    # The emitting scope's own binding wins over the reading scope's.
    test-emitter-binding-wins = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe";
        den.policies.net =
          {
            host,
            user ? null,
            ...
          }:
          [ (den.lib.policy.resolve { networks = if user == null then "host-net" else "user-net"; }) ];
        den.policies.ex = { user, ... }: [ (den.lib.policy.pipe.from "q" [ den.lib.policy.pipe.expose ]) ];
        den.schema.host.includes = [ den.policies.net ];
        den.schema.user.includes = [
          den.policies.ex
          den.policies.net
        ];
        den.aspects.tux.q = { networks, config, ... }: "got:${networks}";
        den.aspects.igloo.nixos = { q, ... }: sees // { config.hostSees = q; };
        expr = igloo.hostSees;
        expected = [ "got:user-net" ];
      }
    );

    # A quirk value can't take another quirk as an argument: it would get the
    # reading scope's view of that quirk, not its own.
    test-quirk-input-refused = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe";
        den.attributes.other.description = "probe other";
        den.policies.ex = { user, ... }: [ (den.lib.policy.pipe.from "q" [ den.lib.policy.pipe.expose ]) ];
        den.schema.user.includes = [ den.policies.ex ];
        den.aspects.tux.other = [ "u" ];
        den.aspects.igloo.other = [ "h" ];
        den.aspects.tux.q = { other, config, ... }: "got:${toString other}";
        den.aspects.igloo.nixos = { q, ... }: sees // { config.hostSees = q; };
        expr = igloo.hostSees;
        expectedError = {
          type = "ThrownError";
          msg = "den\\.attributes\\.q \\(emitted by tux at .*\\) takes den\\.attributes\\.other as an argument";
        };
      }
    );

    # An optional Den arg the emitting scope doesn't bind takes its default, even
    # where the reading module system has an argument of the same name.
    test-absent-optional-den-arg-takes-default = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe";
        den.aspects.igloo = {
          q =
            {
              user ? null,
              config,
              ...
            }:
            if user == null then "default" else "leaked:${toString user}";
          nixos =
            { q, ... }:
            sees
            // {
              config.hostSees = q;
              config._module.args.user = "sentinel";
            };
        };
        expr = igloo.hostSees;
        expected = [ "default" ];
      }
    );

    # The same refusal on a collected value, which is resolved at its source.
    test-quirk-input-refused-when-collected = denTest (
      { den, tuxHm, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.q.description = "probe";
        den.attributes.other.description = "probe other";
        den.policies.coll =
          { user, ... }:
          [
            (den.lib.policy.pipe.from "q" [
              (den.lib.policy.pipe.collectAll (
                {
                  host,
                  user ? null,
                  ...
                }:
                user == null
              ))
            ])
          ];
        den.schema.user.includes = [ den.policies.coll ];
        den.aspects.igloo.other = [ "h" ];
        den.aspects.igloo.q = { other, ... }: "got:${toString other}";
        den.aspects.tux.homeManager =
          { q, ... }:
          {
            options.userSees = lib.mkOption { type = lib.types.raw; };
            config.userSees = q;
          };
        expr = tuxHm.userSees;
        expectedError = {
          type = "ThrownError";
          msg = "den\\.attributes\\.q \\(emitted by igloo at .*\\) takes den\\.attributes\\.other as an argument";
        };
      }
    );
  };
}
