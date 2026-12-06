# A standalone home whose user no declared host lists binds a typed user of the
# `den.users` registry: schema fields and defaults, registry values at their own
# priorities, and the home's class. A home on a host that lists its user keeps
# that host user's record unchanged.
{ denTest, lib, ... }:
let
  shellOption = {
    den.schema.user.imports = [
      {
        options.shell = lib.mkOption {
          type = lib.types.str;
          default = "bash";
        };
      }
    ];
  };
  tagOption = {
    den.schema.user.imports = [
      {
        options.tag = lib.mkOption { type = lib.types.str; };
      }
    ];
  };
  # Reads the host, which a plain home doesn't have.
  hostEntry =
    { host, ... }:
    {
      tag = host.name;
      shell = "zsh";
    };
  homeOf =
    den: system: name:
    den.homes.${system}.${name};
  hmOf = config: out: config.flake.homeConfigurations.${out}.config;

  # Present only when `homeManager` is in the user's classes, read through the
  # built home-manager config.
  classMarker = {
    homeManager =
      { user, ... }:
      {
        home.sessionVariables = lib.optionalAttrs (builtins.elem "homeManager" user.classes) {
          DEN_CLASS_MARKER = "homeManager";
        };
      };
  };
in
{
  flake.tests.home-registry-binding = {

    test-plain-home-sees-registry-fields = denTest (
      { den, ... }:
      {
        den.users.tux.email = "tux@example.com";
        den.homes.x86_64-linux.tux = { };
        expr = (homeOf den "x86_64-linux" "tux").user.email;
        expected = "tux@example.com";
      }
    );

    # A plain home gets the registry's value, never a host's own value.
    test-plain-home-ignores-host-value = denTest (
      { den, ... }:
      {
        imports = [ shellOption ];
        den.users.tux.shell = lib.mkDefault "zsh";
        den.hosts.x86_64-linux.igloo.users.tux.shell = "fish";
        den.homes.x86_64-linux.tux = { };
        expr = {
          home = (homeOf den "x86_64-linux" "tux").user.shell;
          host = den.hosts.x86_64-linux.igloo.users.tux.shell;
        };
        expected = {
          home = "zsh";
          host = "fish";
        };
      }
    );

    # A home on a host that lists its user sees that host user: host plain
    # beats registry mkDefault, registry mkForce beats host plain.
    test-attached-home-host-plain-wins = denTest (
      { den, ... }:
      {
        imports = [ shellOption ];
        den.users.tux.shell = lib.mkDefault "zsh";
        den.hosts.x86_64-linux.igloo.users.tux.shell = "fish";
        den.homes.x86_64-linux."tux@igloo" = { };
        expr = (homeOf den "x86_64-linux" "tux@igloo").user.shell;
        expected = "fish";
      }
    );
    test-attached-home-registry-force-wins = denTest (
      { den, ... }:
      {
        imports = [ shellOption ];
        den.users.tux.shell = lib.mkForce "zsh";
        den.hosts.x86_64-linux.igloo.users.tux.shell = "fish";
        den.homes.x86_64-linux."tux@igloo" = { };
        expr = {
          home = (homeOf den "x86_64-linux" "tux@igloo").user.shell;
          host = den.hosts.x86_64-linux.igloo.users.tux.shell;
        };
        expected = {
          home = "zsh";
          host = "zsh";
        };
      }
    );

    # The same `@igloo` on a system where igloo isn't declared is context only:
    # the registry value, no host created, igloo's user unchanged.
    test-undeclared-host-takes-registry-only = denTest (
      { den, ... }:
      {
        imports = [ shellOption ];
        den.users.tux.shell = lib.mkDefault "zsh";
        den.hosts.x86_64-linux.igloo.users.tux.shell = "fish";
        den.homes.aarch64-linux."tux@igloo" = { };
        expr = {
          home = (homeOf den "aarch64-linux" "tux@igloo").user.shell;
          armHosts = den.hosts ? aarch64-linux;
          iglooUsers = builtins.attrNames den.hosts.x86_64-linux.igloo.users;
          iglooShell = den.hosts.x86_64-linux.igloo.users.tux.shell;
        };
        expected = {
          home = "zsh";
          armHosts = false;
          iglooUsers = [ "tux" ];
          iglooShell = "fish";
        };
      }
    );

    # A declared host that doesn't list the user: registry fields, that host as
    # the user's host, and the user isn't added to it.
    test-declared-host-without-user = denTest (
      { den, ... }:
      {
        imports = [ shellOption ];
        den.users.tux.shell = "zsh";
        den.hosts.x86_64-linux.igloo.users.pingu = { };
        den.homes.x86_64-linux."tux@igloo" = { };
        expr = {
          inherit ((homeOf den "x86_64-linux" "tux@igloo").user) shell;
          userHost = (homeOf den "x86_64-linux" "tux@igloo").user.host.name;
          iglooUsers = builtins.attrNames den.hosts.x86_64-linux.igloo.users;
        };
        expected = {
          shell = "zsh";
          userHost = "igloo";
          iglooUsers = [ "pingu" ];
        };
      }
    );

    # No registry entry and no host: the schema's default, the identity as
    # before, and the same home output.
    test-unregistered-plain-home-schema-default = denTest (
      { den, config, ... }:
      {
        imports = [ shellOption ];
        den.default.includes = [ den.provides.define-user ];
        den.homes.x86_64-linux.tux = { };
        den.aspects.tux.homeManager.programs.fish.enable = true;
        expr = {
          inherit ((homeOf den "x86_64-linux" "tux").user)
            shell
            name
            userName
            classes
            host
            ;
          inherit ((hmOf config "tux").home) username;
          fish = (hmOf config "tux").programs.fish.enable;
        };
        expected = {
          shell = "bash";
          name = "tux";
          userName = "tux";
          classes = [ "homeManager" ];
          host = null;
          username = "tux";
          fish = true;
        };
      }
    );

    # A whole-entry registry mkDefault reaches a plain home: the home's own
    # membership default never outranks it.
    test-plain-home-entry-mkdefault = denTest (
      { den, ... }:
      {
        imports = [ shellOption ];
        den.users.tux = lib.mkDefault { shell = "zsh"; };
        den.homes.x86_64-linux.tux = { };
        expr = (homeOf den "x86_64-linux" "tux").user.shell;
        expected = "zsh";
      }
    );

    # A whole entry between mkDefault and the membership default still reaches
    # the home.
    test-plain-home-entry-priority-1200 = denTest (
      { den, ... }:
      {
        imports = [ shellOption ];
        den.users.tux = lib.mkOverride 1200 { shell = "zsh"; };
        den.homes.x86_64-linux.tux = { };
        expr = (homeOf den "x86_64-linux" "tux").user.shell;
        expected = "zsh";
      }
    );

    # An undeclared `@host` gives registry functions its synthetic host.
    test-undeclared-host-reaches-registry-function = denTest (
      { den, ... }:
      {
        den.users.tux =
          { host, ... }:
          {
            email = "tux@${host.name}";
          };
        den.homes.aarch64-linux."tux@igloo" = { };
        expr = (homeOf den "aarch64-linux" "tux@igloo").user.email;
        expected = "tux@igloo";
      }
    );

    # Registry mkDefault beats the schema default; registry plain values conflict
    # as they do on a host.
    test-plain-home-registry-default-beats-schema = denTest (
      { den, ... }:
      {
        imports = [ shellOption ];
        den.users.tux.shell = lib.mkDefault "zsh";
        den.homes.x86_64-linux.tux = { };
        expr = (homeOf den "x86_64-linux" "tux").user.shell;
        expected = "zsh";
      }
    );
    test-plain-home-registry-conflict-refuses = denTest (
      { den, ... }:
      {
        imports = [
          shellOption
          { den.users.tux.shell = "zsh"; }
        ];
        den.users.tux.shell = "fish";
        den.homes.x86_64-linux.tux = { };
        expr = (homeOf den "x86_64-linux" "tux").user.shell;
        expectedError = {
          type = "ThrownError";
          msg = "conflicting definition values";
        };
      }
    );

    # One include reading `user` serves the host user and the home alike.
    test-shared-include-host-and-home = denTest (
      {
        den,
        config,
        tuxHm,
        ...
      }:
      {
        imports = [ shellOption ];
        den.default.includes = [ den.provides.define-user ];
        den.users.tux.shell = lib.mkDefault "zsh";
        den.hosts.x86_64-linux.igloo.users.tux = {
          classes = [ "homeManager" ];
          shell = "fish";
        };
        den.homes.x86_64-linux.tux = { };
        den.aspects.tux.homeManager =
          { user, ... }:
          {
            home.sessionVariables.DEN_SHELL = user.shell;
          };
        expr = {
          host = tuxHm.home.sessionVariables.DEN_SHELL;
          home = (hmOf config "tux").home.sessionVariables.DEN_SHELL;
        };
        expected = {
          host = "fish";
          home = "zsh";
        };
      }
    );

    # `user.classes`: an attached home keeps the host user's classes, as on
    # main; any other home has the home's class. Built content follows them.
    test-classes-attached-vs-hostless = denTest (
      {
        den,
        config,
        igloo,
        ...
      }:
      {
        den.default.includes = [ den.provides.define-user ];
        den.hosts.x86_64-linux.igloo.users.tux.classes = [ "user" ];
        den.homes.x86_64-linux."tux@igloo" = { };
        den.homes.x86_64-linux.tux = { };
        den.aspects.tux = {
          includes = [ classMarker ];
          homeManager.programs.fish.enable = true;
        };
        expr = {
          attachedClasses = (homeOf den "x86_64-linux" "tux@igloo").user.classes;
          attachedMarker = (hmOf config "tux@igloo").home.sessionVariables.DEN_CLASS_MARKER or "absent";
          attachedFish = (hmOf config "tux@igloo").programs.fish.enable;
          hostlessClasses = (homeOf den "x86_64-linux" "tux").user.classes;
          hostlessMarker = (hmOf config "tux").home.sessionVariables.DEN_CLASS_MARKER or "absent";
          hostClasses = den.hosts.x86_64-linux.igloo.users.tux.classes;
          hostAccount = igloo.users.users.tux.isNormalUser;
        };
        expected = {
          attachedClasses = [ "user" ];
          attachedMarker = "absent";
          attachedFish = true;
          hostlessClasses = [ "homeManager" ];
          hostlessMarker = "homeManager";
          hostClasses = [ "user" ];
          hostAccount = true;
        };
      }
    );

    # A registry `classes` doesn't change a home's class.
    test-hostless-classes-are-the-homes = denTest (
      { den, ... }:
      {
        den.users.tux.classes = [
          "homeManager"
          "user"
        ];
        den.homes.x86_64-linux.tux = { };
        expr = (homeOf den "x86_64-linux" "tux").user.classes;
        expected = [ "homeManager" ];
      }
    );

    # A hostless user's aspect is the home's own lookup.
    test-hostless-user-aspect = denTest (
      { den, ... }:
      {
        den.homes.x86_64-linux."tux@astra" = { };
        den.aspects.tux.homeManager.programs.fish.enable = true;
        expr =
          let
            home = homeOf den "x86_64-linux" "tux@astra";
          in
          home.user.aspect.name == home.aspect.name;
        expected = true;
      }
    );

    # A strict user schema accepts the registry's `classes` in a home.
    test-strict-schema-registry-classes = denTest (
      { den, ... }:
      {
        imports = [ shellOption ];
        den.schema.user.isStrict = true;
        den.users.tux = {
          classes = [ "homeManager" ];
          shell = "zsh";
        };
        den.homes.x86_64-linux.tux = { };
        expr = (homeOf den "x86_64-linux" "tux").user.shell;
        expected = "zsh";
      }
    );

    # Binding a home forces no other user or home, nor the user's unread fields.
    test-lazy-siblings = denTest (
      { den, ... }:
      {
        den.users.bob = throw "bob forced";
        imports = [ shellOption ];
        den.users.tux.email = "tux@example.com";
        den.users.tux.shell = throw "shell forced";
        den.homes.x86_64-linux.tux = { };
        den.homes.x86_64-linux.bob.description = throw "bob's home forced";
        expr = (homeOf den "x86_64-linux" "tux").user.email;
        expected = "tux@example.com";
      }
    );

    # The read view is unchanged: a home registers no user, and a registry
    # user reads the same with or without a home.
    test-read-view-unaffected = denTest (
      { den, ... }:
      {
        imports = [ shellOption ];
        den.users.tux.shell = lib.mkDefault "zsh";
        den.homes.x86_64-linux.tux = { };
        den.homes.x86_64-linux.homebody = { };
        expr = {
          names = builtins.attrNames den.users;
          tux = den.users.tux;
          homeShell = (homeOf den "x86_64-linux" "tux").user.shell;
        };
        expected = {
          names = [ "tux" ];
          tux.shell = "zsh";
          homeShell = "zsh";
        };
      }
    );

    # A declared registry field that needs a host errors only when read in a
    # plain home (the -nix-unit suite); the user's other fields read.
    test-host-field-siblings-read = denTest (
      { den, ... }:
      {
        imports = [
          shellOption
          tagOption
        ];
        den.users.tux = hostEntry;
        den.homes.x86_64-linux.tux = { };
        expr = (homeOf den "x86_64-linux" "tux").user.shell;
        expected = "zsh";
      }
    );
  };

  # Cells whose error tryEval can't catch; `just ci-deep` runs them.
  flake.tests.home-registry-binding-nix-unit = {

    # A registry field that needs a host errors when read in a plain home; the
    # entry's other fields still read.
    test-host-field-in-plain-home = denTest (
      { den, ... }:
      {
        imports = [
          shellOption
          tagOption
        ];
        den.users.tux = hostEntry;
        den.homes.x86_64-linux.tux = { };
        expr = (homeOf den "x86_64-linux" "tux").user.tag;
        expectedError = {
          type = "TypeError";
          msg = "expected a set but found .*null";
        };
      }
    );

    # A freeform field is merged with the whole user, as on a host: one that
    # needs a host makes a plain home's user unreadable.
    test-freeform-host-field-in-plain-home = denTest (
      { den, ... }:
      {
        imports = [ shellOption ];
        den.users.tux = hostEntry;
        den.homes.x86_64-linux.tux = { };
        expr = (homeOf den "x86_64-linux" "tux").user.shell;
        expectedError = {
          type = "TypeError";
          msg = "expected a set but found .*null";
        };
      }
    );

  };
}
