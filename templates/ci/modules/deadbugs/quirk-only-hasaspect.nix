# Discussion #873: an aspect that only contributes quirk data (no class
# module, no includes) changes what the host becomes through the quirk's
# collector, so `host.hasAspect` read from a class module should count it.
{ denTest, lib, ... }:
let
  # A quirk-only leaf, a collector that assembles the quirk into nixos, and a
  # probe that reports what a class module sees.
  base =
    { den, ... }:
    {
      den.quirks.diskoConfig.description = "disk layout fragments";
      den.aspects.core.disks.root-btrfs.diskoConfig.partitions.root = "btrfs";
      den.aspects.core.disks.collector.nixos =
        { diskoConfig, ... }:
        {
          environment.etc."disko".text = builtins.toJSON diskoConfig;
        };
      den.aspects.core.plain.nixos.environment.etc."plain".text = "x";
      den.aspects.probe.nixos =
        { host, ... }:
        {
          options.probe = lib.mkOption { type = lib.types.raw; };
          config.probe = {
            quirkOnly = host.hasAspect den.aspects.core.disks.root-btrfs;
            plain = host.hasAspect den.aspects.core.plain;
          };
        };
    };
  hostIncludes =
    includes:
    denTest (
      {
        den,
        igloo,
        config,
        ...
      }@args:
      {
        imports = [ (base args) ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.includes = [ den.aspects.probe ] ++ includes den;
        expr = {
          inClassModule = igloo.probe;
          registry = config.den.hosts.x86_64-linux.igloo.hasAspect den.aspects.core.disks.root-btrfs;
        };
        expected = {
          inClassModule = {
            quirkOnly = true;
            plain = true;
          };
          registry = true;
        };
      }
    );
in
{
  flake.tests.quirk-only-hasaspect = {
    # The reported case.
    test-with-collector = hostIncludes (den: [
      den.aspects.core.disks.root-btrfs
      den.aspects.core.disks.collector
      den.aspects.core.plain
    ]);

    # No collector consumes the quirk.
    test-without-collector = hostIncludes (den: [
      den.aspects.core.disks.root-btrfs
      den.aspects.core.plain
    ]);

    # A content-free role that includes the quirk-only aspect counts through it.
    test-role-includes-quirk-only = denTest (
      { den, igloo, ... }@args:
      {
        imports = [ (base args) ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.roles.storage.includes = [ den.aspects.core.disks.root-btrfs ];
        den.aspects.roles.storage-probe.nixos =
          { host, ... }:
          {
            options.roleProbe = lib.mkOption { type = lib.types.raw; };
            config.roleProbe = host.hasAspect den.aspects.roles.storage;
          };
        den.aspects.igloo.includes = [
          den.aspects.probe
          den.aspects.roles.storage
          den.aspects.roles.storage-probe
          den.aspects.core.disks.collector
        ];
        expr = {
          inherit (igloo) roleProbe;
          quirkOnly = igloo.probe.quirkOnly;
        };
        expected = {
          roleProbe = true;
          quirkOnly = true;
        };
      }
    );

    # A quirk-only aspect a user includes stays with the user (#694).
    test-user-included-quirk-only = denTest (
      { den, igloo, ... }@args:
      {
        imports = [ (base args) ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.tux.includes = [ den.aspects.core.disks.root-btrfs ];
        den.aspects.igloo.includes = [
          den.aspects.probe
          den.aspects.core.disks.collector
        ];
        expr = {
          collected = igloo.environment.etc."disko".text;
          hostSees = igloo.probe.quirkOnly;
        };
        # The host doesn't collect a user's quirk, so it doesn't count there.
        expected = {
          collected = "[]";
          hostSees = false;
        };
      }
    );

    # The same, on a host that accepts its users' host content.
    test-user-included-quirk-only-accepted = denTest (
      { den, igloo, ... }@args:
      {
        imports = [ (base args) ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.host.includes = [ den.batteries.user-aspects ];
        den.aspects.tux.includes = [ den.aspects.core.disks.root-btrfs ];
        den.aspects.igloo.includes = [
          den.aspects.probe
          den.aspects.core.disks.collector
        ];
        expr = {
          collected = igloo.environment.etc."disko".text;
          hostSees = igloo.probe.quirkOnly;
        };
        # The host's walk includes the accepted user's scope, so it counts there;
        # the quirk's data still doesn't reach the host's collector.
        expected = {
          collected = "[]";
          hostSees = true;
        };
      }
    );

    # The user that includes it reads true: the quirk is emitted in its scope.
    test-user-reads-own-quirk-only = denTest (
      { den, igloo, ... }@args:
      {
        imports = [ (base args) ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.tux.includes = [
          den.aspects.core.disks.root-btrfs
          den.aspects.user-probe
        ];
        den.aspects.user-probe.user =
          { user, ... }:
          {
            description = if user.hasAspect den.aspects.core.disks.root-btrfs then "has" else "lacks";
          };
        den.aspects.igloo.includes = [ den.aspects.probe ];
        expr = igloo.users.users.tux.description;
        expected = "has";
      }
    );

    # Forwarded into the host by the user's `provides.to-hosts`.
    test-forwarded-by-provides = denTest (
      { den, igloo, ... }@args:
      {
        imports = [ (base args) ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.host.includes = [ den.batteries.mutual-provider ];
        den.aspects.tux.provides.to-hosts.includes = [ den.aspects.core.disks.root-btrfs ];
        den.aspects.tux.includes = [ den.aspects.user-probe ];
        den.aspects.user-probe.user =
          { user, ... }:
          {
            description = if user.hasAspect den.aspects.core.disks.root-btrfs then "has" else "lacks";
          };
        den.aspects.igloo.includes = [
          den.aspects.probe
          den.aspects.core.disks.collector
        ];
        expr = {
          collected = igloo.environment.etc."disko".text;
          hostSees = igloo.probe.quirkOnly;
          userSees = igloo.users.users.tux.description;
        };
        # Counts only where emitted: the user's scope, not the host it reaches.
        expected = {
          collected = "[]";
          hostSees = false;
          userSees = "has";
        };
      }
    );

    # Forwarded into the host by a route of the user's quirk bucket.
    test-forwarded-by-route = denTest (
      { den, igloo, ... }@args:
      {
        imports = [ (base args) ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.tux.includes = [
          den.aspects.core.disks.root-btrfs
          den.aspects.user-probe
          den.aspects.tux.policies.rt
        ];
        den.aspects.tux.policies.rt =
          { host, user, ... }:
          [
            (den.lib.policy.route {
              fromClass = "diskoConfig";
              intoClass = "diskoConfig";
              receiver = host;
            })
          ];
        den.aspects.user-probe.user =
          { user, ... }:
          {
            description = if user.hasAspect den.aspects.core.disks.root-btrfs then "has" else "lacks";
          };
        den.aspects.igloo.includes = [
          den.aspects.probe
          den.aspects.core.disks.collector
        ];
        expr = {
          collected = igloo.environment.etc."disko".text;
          hostSees = igloo.probe.quirkOnly;
          userSees = igloo.users.users.tux.description;
        };
        # Counts only where emitted: the user's scope, not the host it reaches.
        expected = {
          collected = "[]";
          hostSees = false;
          userSees = "has";
        };
      }
    );
  };
}
