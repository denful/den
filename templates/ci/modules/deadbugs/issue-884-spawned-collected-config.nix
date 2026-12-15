# #884: a host homeManager projected onto a user (host-aspects, a spawned node)
# reading a quirk collected across hosts, whose values read `config`, got the
# raw functions. Each value now resolves with the config of the host that
# emitted it.
{ denTest, lib, ... }:
{
  flake.tests.issue-884-spawned-collected-config = {
    test-collected-values-resolve-with-producer-config = denTest (
      { den, tuxHm, ... }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
      in
      {
        den.attributes.homeDirs.description = "per-host settings";
        den.policies.to-fleet = _: [ (resolve.to "fleet" { fleet.name = "fleet"; }) ];
        den.policies.fleet-to-hosts =
          { fleet, ... }:
          lib.concatMap (
            system:
            lib.concatMap (
              hostName:
              let
                host = den.hosts.${system}.${hostName};
              in
              [
                (resolve.to "host" { inherit host; })
                (instantiate host)
              ]
            ) (builtins.attrNames (den.hosts.${system} or { }))
          ) (builtins.attrNames (den.hosts or { }));
        den.policies.collect = _: [ (pipe.from "homeDirs" [ (pipe.collectAll ({ host, ... }: true)) ]) ];
        den.schema.flake.includes = [ den.policies.to-fleet ];
        den.schema.fleet.includes = [ den.policies.fleet-to-hosts ];
        den.schema.host.includes = [ den.policies.collect ];
        den.schema.flake-system.excludes = [
          den.policies.system-to-os-outputs
          den.policies.system-to-hm-outputs
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg.users.alice = { };
        den.aspects.igloo.nixos.networking.hostName = "igloo-cfg";
        den.aspects.iceberg.nixos.networking.hostName = "iceberg-cfg";
        den.aspects.igloo.homeDirs =
          { config, ... }:
          {
            directories = [ config.networking.hostName ];
          };
        den.aspects.iceberg.homeDirs =
          { config, ... }:
          {
            directories = [ config.networking.hostName ];
          };
        den.aspects.igloo.homeManager =
          { homeDirs, lib, ... }:
          {
            home.sessionVariables.DIRS = lib.concatStringsSep "," (
              lib.sort (a: b: a < b) (lib.concatMap (e: e.directories) homeDirs)
            );
          };
        den.aspects.tux.includes = [ den.batteries.host-aspects ];
        expr = tuxHm.home.sessionVariables.DIRS;
        expected = "iceberg-cfg,igloo-cfg";
      }
    );
    # The same collected values read in the host's own NixOS config (the
    # ordinary path) and in its spawned home agree.
    test-spawned-home-and-host-read-the-same-values = denTest (
      {
        den,
        tuxHm,
        igloo,
        ...
      }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
      in
      {
        den.attributes.homeDirs.description = "per-host settings";
        den.policies.to-fleet = _: [ (resolve.to "fleet" { fleet.name = "fleet"; }) ];
        den.policies.fleet-to-hosts =
          { fleet, ... }:
          lib.concatMap (
            system:
            lib.concatMap (
              hostName:
              let
                host = den.hosts.${system}.${hostName};
              in
              [
                (resolve.to "host" { inherit host; })
                (instantiate host)
              ]
            ) (builtins.attrNames (den.hosts.${system} or { }))
          ) (builtins.attrNames (den.hosts or { }));
        den.policies.collect = _: [ (pipe.from "homeDirs" [ (pipe.collectAll ({ host, ... }: true)) ]) ];
        den.schema.flake.includes = [ den.policies.to-fleet ];
        den.schema.fleet.includes = [ den.policies.fleet-to-hosts ];
        den.schema.host.includes = [ den.policies.collect ];
        den.schema.flake-system.excludes = [
          den.policies.system-to-os-outputs
          den.policies.system-to-hm-outputs
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg.users.alice = { };
        den.aspects.igloo.nixos.networking.hostName = "igloo-cfg";
        den.aspects.iceberg.nixos.networking.hostName = "iceberg-cfg";
        den.aspects.igloo.homeDirs =
          { config, ... }:
          {
            directories = [ config.networking.hostName ];
          };
        den.aspects.iceberg.homeDirs =
          { config, ... }:
          {
            directories = [ config.networking.hostName ];
          };
        den.aspects.igloo.homeManager =
          { homeDirs, lib, ... }:
          {
            home.sessionVariables.DIRS = lib.concatStringsSep "," (
              lib.sort (a: b: a < b) (lib.concatMap (e: e.directories) homeDirs)
            );
          };
        den.aspects.hostread.nixos =
          { homeDirs, lib, ... }:
          {
            options.hostSees = lib.mkOption { type = lib.types.str; };
            config.hostSees = lib.concatStringsSep "," (
              lib.sort (a: b: a < b) (lib.concatMap (e: e.directories) homeDirs)
            );
          };
        den.aspects.igloo.includes = [ den.aspects.hostread ];
        den.aspects.tux.includes = [ den.batteries.host-aspects ];
        expr = {
          spawnedHome = tuxHm.home.sessionVariables.DIRS;
          host = igloo.hostSees;
        };
        expected = {
          spawnedHome = "iceberg-cfg,igloo-cfg";
          host = "iceberg-cfg,igloo-cfg";
        };
      }
    );

    # A user's value exposed to its host, reading the user's own config, is
    # collected by another host and read in a spawned node too.
    test-exposed-user-value-resolves-with-its-config = denTest (
      { den, tuxHm, ... }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
      in
      {
        den.attributes.homeDirs.description = "per-host settings";
        den.policies.to-fleet = _: [ (resolve.to "fleet" { fleet.name = "fleet"; }) ];
        den.policies.fleet-to-hosts =
          { fleet, ... }:
          lib.concatMap (
            system:
            lib.concatMap (
              hostName:
              let
                host = den.hosts.${system}.${hostName};
              in
              [
                (resolve.to "host" { inherit host; })
                (instantiate host)
              ]
            ) (builtins.attrNames (den.hosts.${system} or { }))
          ) (builtins.attrNames (den.hosts or { }));
        den.policies.collect =
          {
            host,
            user ? null,
            ...
          }:
          lib.optional (user == null) (pipe.from "homeDirs" [ (pipe.collectAll ({ host, ... }: true)) ]);
        den.policies.up =
          { user, ... }: lib.optional (user.name == "alice") (pipe.from "homeDirs" [ pipe.expose ]);
        den.schema.flake.includes = [ den.policies.to-fleet ];
        den.schema.fleet.includes = [ den.policies.fleet-to-hosts ];
        den.schema.host.includes = [ den.policies.collect ];
        den.schema.user.includes = [ den.policies.up ];
        den.schema.flake-system.excludes = [
          den.policies.system-to-os-outputs
          den.policies.system-to-hm-outputs
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg.users.alice = { };
        den.aspects.iceberg.nixos.networking.hostName = "iceberg-cfg";
        den.aspects.iceberg.homeDirs = { config, ... }: [ config.networking.hostName ];
        den.aspects.alice.homeDirs = { config, ... }: [ "user-${config.home.username}" ];
        den.aspects.igloo.homeManager =
          { homeDirs, lib, ... }:
          {
            home.sessionVariables.DIRS = lib.concatStringsSep "," (lib.sort (a: b: a < b) homeDirs);
          };
        den.aspects.tux.includes = [ den.batteries.host-aspects ];
        expr = tuxHm.home.sessionVariables.DIRS;
        expected = "iceberg-cfg,user-alice";
      }
    );
    # The same value collected by another host and read there (no spawned node).
    test-exposed-user-value-collected-by-another-host = denTest (
      { den, igloo, ... }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
      in
      {
        den.attributes.homeDirs.description = "per-host settings";
        den.policies.to-fleet = _: [ (resolve.to "fleet" { fleet.name = "fleet"; }) ];
        den.policies.fleet-to-hosts =
          { fleet, ... }:
          lib.concatMap (
            system:
            lib.concatMap (
              hostName:
              let
                host = den.hosts.${system}.${hostName};
              in
              [
                (resolve.to "host" { inherit host; })
                (instantiate host)
              ]
            ) (builtins.attrNames (den.hosts.${system} or { }))
          ) (builtins.attrNames (den.hosts or { }));
        den.policies.collect =
          {
            host,
            user ? null,
            ...
          }:
          lib.optional (user == null) (pipe.from "homeDirs" [ (pipe.collectAll ({ host, ... }: true)) ]);
        den.policies.up =
          { user, ... }: lib.optional (user.name == "alice") (pipe.from "homeDirs" [ pipe.expose ]);
        den.schema.flake.includes = [ den.policies.to-fleet ];
        den.schema.fleet.includes = [ den.policies.fleet-to-hosts ];
        den.schema.host.includes = [ den.policies.collect ];
        den.schema.user.includes = [ den.policies.up ];
        den.schema.flake-system.excludes = [
          den.policies.system-to-os-outputs
          den.policies.system-to-hm-outputs
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg.users.alice = { };
        den.aspects.iceberg.nixos.networking.hostName = "iceberg-cfg";
        den.aspects.iceberg.homeDirs = { config, ... }: [ config.networking.hostName ];
        den.aspects.alice.homeDirs = { config, ... }: [ "user-${config.home.username}" ];
        den.aspects.igloo.nixos =
          { homeDirs, lib, ... }:
          {
            environment.etc.dirs.text = lib.concatStringsSep "," (lib.sort (a: b: a < b) homeDirs);
          };
        expr = igloo.environment.etc.dirs.text;
        expected = "iceberg-cfg,user-alice";
      }
    );

    # A producer of another class: a darwin host's value, read with its darwin
    # config in a NixOS host's spawned node.
    test-darwin-producer-resolves-with-its-config = denTest (
      { den, tuxHm, ... }:
      {
        den.attributes.homeDirs.description = "per-host settings";
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.aarch64-darwin.apple = { };
        den.aspects.apple.darwin.networking.hostName = "apple-cfg";
        den.aspects.apple.homeDirs = { config, ... }: [ config.networking.hostName ];
        den.policies.collect =
          {
            host,
            user ? null,
            ...
          }:
          lib.optional (user == null && host.name == "igloo") (
            den.lib.policy.pipe.from "homeDirs" [
              (den.lib.policy.pipe.collectAll ({ host, ... }: host.name == "apple"))
            ]
          );
        den.schema.host.includes = [ den.policies.collect ];
        den.aspects.igloo.homeManager =
          { homeDirs, lib, ... }:
          {
            home.sessionVariables.DIRS = lib.concatStringsSep "," homeDirs;
          };
        den.aspects.tux.includes = [ den.batteries.host-aspects ];
        expr = tuxHm.home.sessionVariables.DIRS;
        expected = "apple-cfg";
      }
    );

    # A host's own value that also takes a module argument (`pkgs` here; nothing
    # Den binds) stays for the reader's module system to supply, and still
    # reads its host's config.
    test-own-value-with-module-arg = denTest (
      { den, tuxHm, ... }:
      {
        den.attributes.homeDirs.description = "per-host settings";
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.nixos.networking.hostName = "igloo-cfg";
        # A host-level binding makes the quirk the host's (not projected onto tux).
        den.policies.bind =
          {
            host,
            user ? null,
            ...
          }:
          lib.optional (user == null) (den.lib.policy.pipe.from "homeDirs" [ ]);
        den.schema.host.includes = [ den.policies.bind ];
        den.aspects.igloo.homeDirs =
          { config, pkgs, ... }: [ "${pkgs.hello.pname}@${config.networking.hostName}" ];
        den.aspects.igloo.homeManager =
          { homeDirs, lib, ... }:
          {
            home.sessionVariables.DIRS = lib.concatStringsSep "," homeDirs;
          };
        den.aspects.tux.includes = [ den.batteries.host-aspects ];
        expr = tuxHm.home.sessionVariables.DIRS;
        expected = "hello@igloo-cfg";
      }
    );
    # A producer of a custom entity kind, instantiated by a policy with an
    # output: its config-reading value, collected by a host, resolves with the
    # kind's own config when read in the host's spawned home.
    test-custom-kind-producer-in-spawned-home = denTest (
      { den, tuxHm, ... }:
      let
        inherit (den.lib.policy) pipe resolve instantiate;
      in
      {
        den.attributes.homeDirs.description = "per-host settings";
        den.schema.box = {
          isEntity = true;
          parent = "fleet";
        };
        den.policies.to-fleet = _: [ (resolve.to "fleet" { fleet.name = "fleet"; }) ];
        den.policies.fleet-to =
          { fleet, ... }:
          [
            (resolve.to "host" { host = den.hosts.x86_64-linux.igloo; })
            (instantiate den.hosts.x86_64-linux.igloo)
            (resolve.to "box" { box = den.hosts.x86_64-linux.boxhost; })
            (instantiate den.hosts.x86_64-linux.boxhost)
          ];
        den.policies.collect =
          {
            host,
            user ? null,
            ...
          }:
          lib.optional (user == null) (pipe.from "homeDirs" [ (pipe.collectAll ({ box, ... }: true)) ]);
        den.schema.flake.includes = [ den.policies.to-fleet ];
        den.schema.fleet.includes = [ den.policies.fleet-to ];
        den.schema.host.includes = [ den.policies.collect ];
        den.schema.box.includes = [ den.aspects.boxvals ];
        den.schema.flake-system.excludes = [
          den.policies.system-to-os-outputs
          den.policies.system-to-hm-outputs
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.boxhost = { };
        den.aspects.boxhost.nixos.networking.hostName = "box-cfg";
        den.aspects.igloo.nixos.networking.hostName = "igloo-cfg";
        den.aspects.boxvals.homeDirs = { config, ... }: [ config.networking.hostName ];
        den.aspects.igloo.homeManager =
          { homeDirs, lib, ... }:
          {
            home.sessionVariables.DIRS = lib.concatStringsSep "," homeDirs;
          };
        den.aspects.tux.includes = [ den.batteries.host-aspects ];
        expr = tuxHm.home.sessionVariables.DIRS;
        expected = "box-cfg";
      }
    );
  };
}
