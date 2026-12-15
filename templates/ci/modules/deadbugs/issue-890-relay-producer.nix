# #890: a config-reading quirk value exposed past its first parent into a scope
# with no config (here, iceberg exposes to the fleet) reached a host that
# inherits the fleet's pool with its producer lost: a host's value read the
# reader's config, a user's value a host config. Such a value is now resolved
# with its producer's config where it enters the config-less scope; a group
# combined at a relaying scope resolves each member with its own producer.
{ denTest, lib, ... }:
let
  relay =
    {
      aliceExposes ? true,
      fleetBroadcasts ? true,
      fleetBinds ? false,
      icebergValue ? { config, ... }: [ config.networking.hostName ],
    }:
    icebergStages: expected:
    denTest (
      { den, igloo, ... }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
      in
      {
        den.attributes.homeDirs.description = "per-host settings";
        den.policies.to-fleet = _: [ (resolve.to "fleet" { fleet.name = "fleet"; }) ];
        den.policies.fleet-to-hosts =
          { fleet, ... }:
          lib.concatMap
            (
              n:
              let
                host = den.hosts.x86_64-linux.${n};
              in
              [
                (resolve.to "host" { inherit host; })
                (instantiate host)
              ]
            )
            [
              "igloo"
              "iceberg"
            ];
        den.policies.up =
          { user, ... }:
          lib.optional (aliceExposes && user.name == "alice") (pipe.from "homeDirs" [ pipe.expose ]);
        den.policies.reexpose =
          {
            host,
            user ? null,
            ...
          }:
          lib.optional (user == null && host.name == "iceberg") (pipe.from "homeDirs" (icebergStages pipe));
        den.policies.bc =
          {
            fleet,
            host ? null,
            ...
          }:
          lib.optional (fleetBroadcasts && host == null) (
            pipe.from "homeDirs" [
              (pipe.broadcast (
                {
                  host,
                  user ? null,
                  ...
                }:
                user == null && host.name == "igloo"
              ))
            ]
          );
        den.policies.bind =
          {
            fleet,
            host ? null,
            ...
          }:
          lib.optional (fleetBinds && host == null) (pipe.from "homeDirs" [ ]);
        den.schema.flake.includes = [ den.policies.to-fleet ];
        den.schema.fleet.includes = [
          den.policies.fleet-to-hosts
          den.policies.bc
          den.policies.bind
        ];
        den.schema.host.includes = [ den.policies.reexpose ];
        den.schema.user.includes = [ den.policies.up ];
        den.schema.flake-system.excludes = [
          den.policies.system-to-os-outputs
          den.policies.system-to-hm-outputs
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg.users.alice = { };
        den.aspects.iceberg.nixos.networking.hostName = "iceberg-cfg";
        den.aspects.iceberg.homeDirs = icebergValue;
        # Only a Home Manager config has `home`: read anywhere else, this fails.
        den.aspects.alice.homeDirs = { config, ... }: [ "user-${config.home.username}" ];
        den.aspects.igloo.nixos =
          { homeDirs, lib, ... }:
          {
            options.seen = lib.mkOption { type = lib.types.raw; };
            config.seen = homeDirs;
            config.networking.hostName = "igloo-cfg";
          };
        expr = igloo.seen;
        inherit expected;
      }
    );
in
{
  flake.tests.issue-890-relay-producer = {
    test-host-value-keeps-its-producer = relay { aliceExposes = false; } (pipe: [ pipe.expose ]) [
      "iceberg-cfg"
    ];
    test-user-value-keeps-its-producer = relay { } (pipe: [ pipe.expose ]) [
      "iceberg-cfg"
      "user-alice"
    ];
    # A group combined at the relaying host holds values from two producers
    # (alice and iceberg): each resolves with its own, once; what the host added
    # stays its.
    test-mixed-producer-group-append =
      relay { }
        (pipe: [
          (pipe.append "iceberg-appended")
          pipe.expose
        ])
        [
          "iceberg-cfg"
          "user-alice"
          "iceberg-appended"
        ];
    test-mixed-producer-group-fold = relay { } (pipe: [
      (pipe.fold (acc: v: if acc == "" then v else "${acc}+${v}") "")
      pipe.expose
    ]) [ "iceberg-cfg+user-alice" ];
    # The same values reach igloo through a plain binding at the fleet.
    test-fleet-binding-without-broadcast = relay {
      aliceExposes = false;
      fleetBroadcasts = false;
      fleetBinds = true;
    } (pipe: [ pipe.expose ]) [ "iceberg-cfg" ];
    # Control: broadcasting straight from the producer, no relay, already worked.
    test-direct-broadcast = relay { fleetBroadcasts = false; } (pipe: [
      (pipe.broadcast (
        {
          host,
          user ? null,
          ...
        }:
        user == null && host.name == "igloo"
      ))
    ]) [ "iceberg-cfg" ];
    # A value needing a module argument only the reader has (`pkgs`) can't be
    # resolved at its producer: it stays deferred and works at the reader, as
    # long as it doesn't read `config`.
    test-reader-only-argument-stays-lazy = relay {
      aliceExposes = false;
      icebergValue = { config, pkgs, ... }: [ "pkg-${pkgs.hello.pname}" ];
    } (pipe: [ pipe.expose ]) [ "pkg-hello" ];
    # A value reading `config` that also needs `pkgs`, which only the reader
    # has: `pkgs` comes from the reader, `config` from the producer, never the
    # reader's.
    test-reader-arg-and-config-reads-producer = relay {
      aliceExposes = false;
      icebergValue = { config, pkgs, ... }: [ "${pkgs.hello.pname}@${config.networking.hostName}" ];
    } (pipe: [ pipe.expose ]) [ "hello@iceberg-cfg" ];
  };
}
