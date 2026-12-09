# Backs docs/src/content/docs/core-concepts/parametric-aspects.mdx: each binding rule as printed.
{ denTest, lib, ... }:
let
  twoUsers = {
    den.hosts.x86_64-linux.igloo.users = {
      tux = { };
      pingu = { };
    };
  };
  groupsOf = igloo: name: igloo.users.users.${name}.extraGroups;
  sorted = lib.sort (a: b: a < b);
in
{
  flake.tests.docs-parametric = {
    # Rule 1, host scope: the host's own kind binds once.
    test-host-arg-binds-at-host = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo.includes = [ den.aspects.networking ];
        den.aspects.networking =
          { host, ... }:
          {
            nixos.networking.hostName = host.name;
          };
        expr = igloo.networking.hostName;
        expected = "igloo";
      }
    );

    # Rule 1, user scope: only the including user gets it; `host` is an ancestor, so in context.
    test-user-arg-binds-once-at-user = denTest (
      { den, igloo, ... }:
      lib.recursiveUpdate twoUsers {
        den.aspects.tux.includes = [ den.aspects.login-banner ];
        den.aspects.login-banner =
          { host, user, ... }:
          {
            homeManager.home.sessionVariables.GREETING = "${user.name}@${host.name}";
          };
        expr = map (n: igloo.home-manager.users.${n}.home.sessionVariables.GREETING or null) [
          "tux"
          "pingu"
        ];
        expected = [
          "tux@igloo"
          null
        ];
      }
    );

    # Rule 2: a descendant kind fans out, one copy per user, emitted on the host.
    test-user-arg-fans-out-at-host = denTest (
      { den, igloo, ... }:
      lib.recursiveUpdate twoUsers {
        den.aspects.igloo.includes = [ den.aspects.user-groups ];
        den.aspects.user-groups =
          { host, user, ... }:
          {
            nixos.users.users.${user.userName}.extraGroups = [ "wheel" ];
          };
        expr = map (groupsOf igloo) [
          "tux"
          "pingu"
        ];
        expected = [
          [ "wheel" ]
          [ "wheel" ]
        ];
      }
    );

    test-home-arg-standalone = denTest (
      { den, config, ... }:
      {
        den.homes.x86_64-linux.pingu = { };
        den.aspects.pingu.includes = [
          den.batteries.define-user
          den.aspects.shell-config
        ];
        den.aspects.shell-config =
          { home, ... }:
          {
            homeManager.programs.zsh.enable = true;
          };
        expr = config.flake.homeConfigurations.pingu.config.programs.zsh.enable;
        expected = true;
      }
    );

    # Rule 3: `home` is neither in a host's context nor below it.
    test-home-arg-at-host-is-inert = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.includes = [ den.aspects.shell-config ];
        den.aspects.shell-config =
          { home, ... }:
          {
            nixos.environment.etc.shell-config.text = home.name;
          };
        expr = igloo.environment.etc ? shell-config;
        expected = false;
      }
    );

    # A schema entry is an entity kind only with instance options or isEntity.
    test-schema-entry-kind = denTest (
      { config, ... }:
      {
        den.schema.placeholder.includes = [ ];
        den.schema.marked.isEntity = true;
        den.schema.rack.options.label = lib.mkOption { type = lib.types.str; };
        expr = map (k: config.den.schema.${k}.isEntity) [
          "placeholder"
          "marked"
          "rack"
        ];
        expected = [
          false
          true
          true
        ];
      }
    );

    # A standalone home bound to a host resolves on its own, not under the host.
    test-bound-home-not-fanned = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.homes.x86_64-linux."tux@igloo" = { };
        den.aspects.igloo.includes = [ den.aspects.shell-config ];
        den.aspects.shell-config =
          { home, ... }:
          {
            nixos.environment.etc.shell-config.text = home.name;
          };
        expr = igloo.environment.etc ? shell-config;
        expected = false;
      }
    );

    test-user-arg-no-users-is-inert = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo.includes = [ den.aspects.user-groups ];
        den.aspects.user-groups =
          { user, ... }:
          {
            nixos.environment.etc.user-groups.text = user.name;
          };
        expr = igloo.environment.etc ? user-groups;
        expected = false;
      }
    );

    test-non-entity-arg-never-supplied = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo.includes = [ den.aspects.uses-foo ];
        den.aspects.uses-foo =
          { foo, ... }:
          {
            nixos.environment.etc.uses-foo.text = foo;
          };
        expr = igloo.environment.etc ? uses-foo;
        expected = false;
      }
    );

    test-static-aspect-applies = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo.includes = [ den.aspects.firewall ];
        den.aspects.firewall.nixos.networking.firewall.enable = true;
        expr = igloo.networking.firewall.enable;
        expected = true;
      }
    );

    # Tabs: the same result from the aspect level and from the class module.
    test-aspect-level-form = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo.includes = [ den.aspects.laptop ];
        den.aspects.laptop =
          { host, ... }:
          {
            nixos.networking.hostName = host.name;
            includes = lib.optional (host.system == "x86_64-linux") den.aspects.firewall;
          };
        den.aspects.firewall.nixos.networking.firewall.enable = true;
        expr = {
          inherit (igloo.networking) hostName;
          firewall = igloo.networking.firewall.enable;
        };
        expected = {
          hostName = "igloo";
          firewall = true;
        };
      }
    );

    test-class-module-form = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo.includes = [ den.aspects.laptop ];
        den.aspects.laptop.nixos =
          { host, config, ... }:
          {
            networking.hostName = host.name;
          };
        expr = igloo.networking.hostName;
        expected = "igloo";
      }
    );

    test-static-class-module-descendant-fans-out = denTest (
      { den, igloo, ... }:
      lib.recursiveUpdate twoUsers {
        den.aspects.igloo.includes = [ den.aspects.desktop ];
        den.aspects.desktop.nixos =
          { user, ... }:
          {
            users.users.${user.userName}.extraGroups = [
              "video"
              "input"
            ];
          };
        expr = map (groupsOf igloo) [
          "tux"
          "pingu"
        ];
        expected = [
          [
            "video"
            "input"
          ]
          [
            "video"
            "input"
          ]
        ];
      }
    );

    test-fanned-children = denTest (
      { den, igloo, ... }:
      lib.recursiveUpdate twoUsers {
        den.aspects.igloo.includes = [ den.aspects.per-user ];
        den.aspects.per-user =
          { user, ... }:
          {
            nixos.users.users.${user.name}.extraGroups = [ "wheel" ];
            includes = [
              den.aspects.groups
              (
                { user, ... }:
                {
                  nixos.users.users.${user.name}.extraGroups = [ "video" ];
                }
              )
            ];
          };
        den.aspects.groups =
          { user, ... }:
          {
            nixos.users.users.${user.name}.extraGroups = [ "audio" ];
          };
        expr = map (n: sorted (groupsOf igloo n)) [
          "tux"
          "pingu"
        ];
        expected = [
          [
            "audio"
            "video"
            "wheel"
          ]
          [
            "audio"
            "video"
            "wheel"
          ]
        ];
      }
    );

    # Known limitation: a child closing over the parent's `user` keeps one user's copy.
    test-closure-child-limitation = denTest (
      { den, igloo, ... }:
      lib.recursiveUpdate twoUsers {
        den.aspects.igloo.includes = [ den.aspects.per-user ];
        den.aspects.per-user =
          { user, ... }:
          {
            includes = [ { nixos.users.users.${user.name}.extraGroups = [ "video" ]; } ];
          };
        expr = map (groupsOf igloo) [
          "pingu"
          "tux"
        ];
        expected = [
          [ "video" ]
          [ ]
        ];
      }
    );
  };
}
