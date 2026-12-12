{ denTest, ... }:
let
  etc = cfg: n: cfg.environment.etc.${n}.text or "<absent>";

  bootable = {
    fileSystems."/" = {
      device = "/dev/null";
      fsType = "ext4";
    };
    boot.loader.grub.enable = false;
  };

  fixture =
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.schema.host.includes = [ den.batteries.specialisations ];
      den.schema.user.includes = [ den.batteries.specialisations ];
      den.default.nixos.environment.etc.dflt.text = "dflt";
      den.aspects.igloo.nixos = bootable // {
        users.users.tux.isNormalUser = true;
        environment.etc.base.text = "base";
      };
      den.aspects.proton.nixos.environment.etc.proton.text = "proton";
      den.aspects.steam = {
        includes = [ den.aspects.proton ];
        nixos =
          { config, lib, ... }:
          {
            environment.etc.steam.text = "steam";
            environment.etc.seen.text = lib.boolToString config.isSpecialisation;
          };
      };
      den.aspects.unrelated.nixos.environment.etc.unrelated.text = "unrelated";
    };

  gaming = cfg: cfg.specialisation.gaming.configuration;

  # iceberg collects igloo's `addrs`; igloo's gaming specialisation emits its own.
  fleet =
    collect:
    { den, lib, ... }@a:
    {
      imports = [ (fixture a) ];
      den.quirks.addrs.description = "addresses";
      den.hosts.x86_64-linux.iceberg.users.tux = { };
      den.aspects.iceberg = {
        includes = [ den.aspects.addrs-consumer ];
        nixos = bootable // {
          users.users.tux.isNormalUser = true;
        };
      };
      den.aspects.addrs-consumer.nixos =
        { addrs, ... }:
        {
          environment.etc.addrs.text = lib.concatStringsSep "," (lib.sort (x: y: x < y) addrs);
        };
      den.aspects.igloo.addrs = "IGLOO";
      den.aspects.spec-addrs.addrs = "SPEC";
      den.hosts.x86_64-linux.igloo.specialisations.gaming.includes = [ den.aspects.spec-addrs ];
      den.policies.collect-addrs =
        { host, ... }: lib.optional (host.name == "iceberg") (den.lib.policy.pipe.from "addrs" [ collect ]);
      den.schema.host.includes = [ den.policies.collect-addrs ];
    };
in
{
  flake.tests.specialisations-battery = {

    test-placement-only-in-specialisation = denTest (
      { den, igloo, ... }@a:
      {
        imports = [ (fixture a) ];
        den.hosts.x86_64-linux.igloo.specialisations.gaming.includes = [ den.aspects.steam ];
        expr = {
          names = builtins.attrNames igloo.specialisation;
          spec = map (etc (gaming igloo)) [
            "steam"
            "base"
            "dflt"
            "unrelated"
          ];
          base = map (etc igloo) [
            "steam"
            "proton"
            "base"
            "dflt"
          ];
        };
        expected = {
          names = [ "gaming" ];
          spec = [
            "steam"
            "base"
            "dflt"
            "<absent>"
          ];
          base = [
            "<absent>"
            "<absent>"
            "base"
            "dflt"
          ];
        };
      }
    );

    test-transitive-includes = denTest (
      { den, igloo, ... }@a:
      {
        imports = [ (fixture a) ];
        den.hosts.x86_64-linux.igloo.specialisations.gaming.includes = [ den.aspects.steam ];
        expr = [
          (etc (gaming igloo) "proton")
          (etc igloo "proton")
        ];
        expected = [
          "proton"
          "<absent>"
        ];
      }
    );

    test-function-module-sees-specialisation-config = denTest (
      { den, igloo, ... }@a:
      {
        imports = [ (fixture a) ];
        den.hosts.x86_64-linux.igloo.specialisations.gaming.includes = [ den.aspects.steam ];
        expr = etc (gaming igloo) "seen";
        expected = "true";
      }
    );

    test-two-specialisations = denTest (
      { den, igloo, ... }@a:
      {
        imports = [ (fixture a) ];
        den.hosts.x86_64-linux.igloo.specialisations = {
          gaming.includes = [ den.aspects.steam ];
          work.includes = [ den.aspects.unrelated ];
        };
        expr = {
          names = builtins.attrNames igloo.specialisation;
          gaming = map (etc (gaming igloo)) [
            "steam"
            "unrelated"
          ];
          work = map (etc igloo.specialisation.work.configuration) [
            "steam"
            "unrelated"
            "base"
          ];
          base = map (etc igloo) [
            "steam"
            "unrelated"
          ];
        };
        expected = {
          names = [
            "gaming"
            "work"
          ];
          gaming = [
            "steam"
            "<absent>"
          ];
          work = [
            "<absent>"
            "unrelated"
            "base"
          ];
          base = [
            "<absent>"
            "<absent>"
          ];
        };
      }
    );

    test-same-name-on-two-hosts = denTest (
      {
        den,
        igloo,
        iceberg,
        ...
      }@a:
      {
        imports = [ (fixture a) ];
        den.hosts.x86_64-linux.iceberg.users.tux = { };
        den.aspects.iceberg.nixos = bootable // {
          users.users.tux.isNormalUser = true;
        };
        den.hosts.x86_64-linux.igloo.specialisations.gaming.includes = [ den.aspects.steam ];
        den.hosts.x86_64-linux.iceberg.specialisations.gaming.includes = [ den.aspects.unrelated ];
        expr = {
          igloo = map (etc (gaming igloo)) [
            "steam"
            "unrelated"
          ];
          iceberg = map (etc (gaming iceberg)) [
            "steam"
            "unrelated"
          ];
          icebergBase = etc iceberg "unrelated";
        };
        expected = {
          igloo = [
            "steam"
            "<absent>"
          ];
          iceberg = [
            "<absent>"
            "unrelated"
          ];
          icebergBase = "<absent>";
        };
      }
    );

    # A nested child of an aspect the base includes is applied only where it is included.
    test-nested-named-aspect = denTest (
      { den, igloo, ... }@a:
      {
        imports = [ (fixture a) ];
        den.aspects.igloo.includes = [ den.aspects.steam ];
        den.aspects.steam.gaming-mode.nixos.environment.etc.gaming-mode.text = "gaming-mode";
        den.hosts.x86_64-linux.igloo.specialisations.gaming.includes = [ den.aspects.steam.gaming-mode ];
        expr = {
          spec = map (etc (gaming igloo)) [
            "gaming-mode"
            "steam"
          ];
          base = map (etc igloo) [
            "gaming-mode"
            "steam"
          ];
        };
        expected = {
          spec = [
            "gaming-mode"
            "steam"
          ];
          base = [
            "<absent>"
            "steam"
          ];
        };
      }
    );

    # Quirk data is scope-local: a consumer inherited from the base sees the host's
    # values; one included in the specialisation sees the specialisation's.
    test-quirk-spec-local-consumer = denTest (
      { den, igloo, ... }@a:
      let
        consumer = name: {
          nixos =
            { fw-ports, lib, ... }:
            {
              environment.etc.${name}.text = lib.concatStrings fw-ports;
            };
        };
      in
      {
        imports = [ (fixture a) ];
        den.quirks.fw-ports.description = "ports";
        den.aspects.fw = consumer "fw";
        den.aspects.fw-local = consumer "fw-local";
        den.aspects.igloo = {
          includes = [ den.aspects.fw ];
          fw-ports = [ "A" ];
        };
        den.aspects.gaming-ports.fw-ports = [ "B" ];
        den.hosts.x86_64-linux.igloo.specialisations = {
          gaming.includes = [
            den.aspects.gaming-ports
            den.aspects.fw-local
          ];
          office = { };
        };
        expr = {
          base = map (etc igloo) [
            "fw"
            "fw-local"
          ];
          gaming = map (etc (gaming igloo)) [
            "fw"
            "fw-local"
          ];
          office = map (etc igloo.specialisation.office.configuration) [
            "fw"
            "fw-local"
          ];
        };
        expected = {
          base = [
            "A"
            "<absent>"
          ];
          gaming = [
            "A"
            "B"
          ];
          office = [
            "A"
            "<absent>"
          ];
        };
      }
    );

    # Host-only pipe predicates don't collect specialisation scopes.
    test-pipe-collect-host-only = denTest (
      { den, iceberg, ... }@a:
      {
        imports = [ (fleet (den.lib.policy.pipe.collect ({ host, ... }: true)) a) ];
        expr = etc iceberg "addrs";
        expected = "IGLOO";
      }
    );

    test-pipe-collectAll-host-only = denTest (
      { den, iceberg, ... }@a:
      {
        imports = [ (fleet (den.lib.policy.pipe.collectAll ({ host, ... }: true)) a) ];
        expr = etc iceberg "addrs";
        expected = "IGLOO";
      }
    );

    # A predicate naming `specialisation` reaches specialisation scopes on purpose.
    test-pipe-collectAll-specialisation = denTest (
      {
        den,
        lib,
        iceberg,
        ...
      }@a:
      {
        imports = [ (fleet (den.lib.policy.pipe.collectAll ({ host, specialisation, ... }: true)) a) ];
        expr = lib.elem "SPEC" (lib.splitString "," (etc iceberg "addrs"));
        expected = true;
      }
    );

    # Static and function modules dedup by module key; a parametric one is imported again (pinned).
    test-dedup-against-base = denTest (
      { den, igloo, ... }@a:
      {
        imports = [ (fixture a) ];
        den.aspects.shared.nixos.users.users.tux.extraGroups = [ "static" ];
        den.aspects.fshared.nixos = _: { users.users.tux.extraGroups = [ "function" ]; };
        den.aspects.pshared.includes = [
          (
            { host, ... }:
            {
              nixos.users.users.tux.extraGroups = [ "param-${host.name}" ];
            }
          )
        ];
        den.aspects.igloo.includes = [
          den.aspects.shared
          den.aspects.fshared
          den.aspects.pshared
        ];
        den.hosts.x86_64-linux.igloo.specialisations.gaming.includes = [
          den.aspects.shared
          den.aspects.fshared
          den.aspects.pshared
        ];
        expr = {
          base = igloo.users.users.tux.extraGroups;
          spec = (gaming igloo).users.users.tux.extraGroups;
        };
        expected = {
          base = [
            "static"
            "function"
            "param-igloo"
          ];
          spec = [
            "static"
            "function"
            "param-igloo"
            "param-igloo"
          ];
        };
      }
    );

    # A fresh child gets only its includes plus hostPlatform and the parent's stateVersion.
    test-no-inherit-parent-config = denTest (
      {
        den,
        lib,
        igloo,
        ...
      }@a:
      {
        imports = [ (fixture a) ];
        den.aspects.fresh.nixos = bootable // {
          environment.etc.fresh.text = "fresh";
        };
        den.hosts.x86_64-linux.igloo.specialisations.gaming = {
          includes = [ den.aspects.fresh ];
          inheritParentConfig = false;
        };
        expr = {
          etc = map (etc (gaming igloo)) [
            "fresh"
            "base"
            "dflt"
          ];
          inherit (igloo.specialisation.gaming) inheritParentConfig;
          platform = (gaming igloo).nixpkgs.hostPlatform.system;
          stateVersion = (gaming igloo).system.stateVersion;
          toplevel = lib.hasPrefix "/nix/store/" (gaming igloo).system.build.toplevel.drvPath;
        };
        expected = {
          etc = [
            "fresh"
            "<absent>"
            "<absent>"
          ];
          inheritParentConfig = false;
          platform = "x86_64-linux";
          stateVersion = "25.11";
          toplevel = true;
        };
      }
    );

    test-darwin-refused = denTest (
      { den, apple, ... }:
      {
        den.hosts.aarch64-darwin.apple.users.tux = { };
        den.schema.host.includes = [ den.batteries.specialisations ];
        den.hosts.aarch64-darwin.apple.specialisations.gaming = { };
        expr = apple.networking.hostName;
        expectedError = {
          type = "ThrownError";
          msg = "den: host `apple` declares specialisations \\(gaming\\), but NixOS specialisations need a nixos host and its class is `darwin`";
        };
      }
    );

    # A darwin host without specialisations is untouched by the battery.
    test-darwin-without-specialisations = denTest (
      { den, apple, ... }:
      {
        den.hosts.aarch64-darwin.apple.users.tux = { };
        den.schema.host.includes = [ den.batteries.specialisations ];
        den.aspects.apple.darwin.environment.etc.mac.text = "mac";
        expr = apple.environment.etc.mac.text;
        expected = "mac";
      }
    );

    test-laziness = denTest (
      { den, igloo, ... }@a:
      {
        imports = [ (fixture a) ];
        den.aspects.poison.nixos.environment.etc.poison.text = throw "poison forced";
        den.hosts.x86_64-linux.igloo.specialisations = {
          gaming.includes = [ den.aspects.steam ];
          work.includes = [ den.aspects.poison ];
        };
        expr = [
          (etc (gaming igloo) "steam")
          (etc igloo "base")
        ];
        expected = [
          "steam"
          "base"
        ];
      }
    );

    # Pins what the prototype answers today; the semantics are an open question.
    test-hasaspect-pins = denTest (
      { den, config, ... }@a:
      {
        imports = [ (fixture a) ];
        den.aspects.igloo.includes = [ den.aspects.unrelated ];
        den.hosts.x86_64-linux.igloo.specialisations.gaming.includes = [ den.aspects.steam ];
        expr =
          let
            host = config.den.hosts.x86_64-linux.igloo;
            spec = host.specialisations.gaming;
          in
          {
            hostBase = host.hasAspect den.aspects.unrelated;
            hostSpecOnly = host.hasAspect den.aspects.steam;
            hostSpecOnlyTransitive = host.hasAspect den.aspects.proton;
            specOwn = spec.hasAspect den.aspects.steam;
            specBase = spec.hasAspect den.aspects.unrelated;
          };
        expected = {
          hostBase = true;
          hostSpecOnly = true;
          hostSpecOnlyTransitive = true;
          specOwn = true;
          specBase = false;
        };
      }
    );

    test-toplevel-drvpaths = denTest (
      {
        den,
        lib,
        igloo,
        ...
      }@a:
      {
        imports = [ (fixture a) ];
        den.hosts.x86_64-linux.igloo.specialisations.gaming.includes = [ den.aspects.steam ];
        expr = {
          base = lib.hasPrefix "/nix/store/" igloo.system.build.toplevel.drvPath;
          spec = lib.hasPrefix "/nix/store/" (gaming igloo).system.build.toplevel.drvPath;
          differ = igloo.system.build.toplevel.drvPath != (gaming igloo).system.build.toplevel.drvPath;
        };
        expected = {
          base = true;
          spec = true;
          differ = true;
        };
      }
    );

    # v1 delivers only host-class content of a host specialisation; HM users are inherited.
    test-host-specialisation-home-manager = denTest (
      { den, igloo, ... }@a:
      {
        imports = [ (fixture a) ];
        den.aspects.tux.homeManager.home.sessionPath = [ "/base" ];
        den.aspects.steam.homeManager.home.sessionVariables.STEAM = "steam";
        den.hosts.x86_64-linux.igloo.specialisations.gaming.includes = [ den.aspects.steam ];
        expr = {
          specUsers = builtins.attrNames (gaming igloo).home-manager.users;
          specPath = (gaming igloo).home-manager.users.tux.home.sessionPath;
          specSteam = (gaming igloo).home-manager.users.tux.home.sessionVariables.STEAM or "<absent>";
          baseSteam = igloo.home-manager.users.tux.home.sessionVariables.STEAM or "<absent>";
        };
        expected = {
          specUsers = [ "tux" ];
          specPath = [ "/base" ];
          specSteam = "<absent>";
          baseSteam = "<absent>";
        };
      }
    );

    # HM sets `name` to the user name inside a NixOS-integrated user's specialisation.
    test-user-specialisation = denTest (
      { den, igloo, ... }@a:
      {
        imports = [ (fixture a) ];
        den.aspects.tux.homeManager.home.sessionPath = [ "/base" ];
        den.aspects.dark.homeManager =
          { name, ... }:
          {
            home.sessionVariables.DARK = name;
          };
        den.hosts.x86_64-linux.igloo.users.tux.specialisations.dark.includes = [ den.aspects.dark ];
        expr = {
          spec = igloo.home-manager.users.tux.specialisation.dark.configuration.home.sessionVariables.DARK;
          specPath = igloo.home-manager.users.tux.specialisation.dark.configuration.home.sessionPath;
          base = igloo.home-manager.users.tux.home.sessionVariables.DARK or "<absent>";
          system = builtins.attrNames igloo.specialisation;
        };
        expected = {
          spec = "tux";
          specPath = [ "/base" ];
          base = "<absent>";
          system = [ ];
        };
      }
    );

    test-user-specialisation-dedup = denTest (
      { den, igloo, ... }@a:
      {
        imports = [ (fixture a) ];
        den.aspects.paths.homeManager.home.sessionPath = [ "/shared" ];
        den.aspects.tux.includes = [ den.aspects.paths ];
        den.aspects.dark.includes = [ den.aspects.paths ];
        den.hosts.x86_64-linux.igloo.users.tux.specialisations.dark.includes = [ den.aspects.dark ];
        expr = igloo.home-manager.users.tux.specialisation.dark.configuration.home.sessionPath;
        expected = [ "/shared" ];
      }
    );

    test-home-specialisation = denTest (
      { den, config, ... }:
      {
        den.homes.x86_64-linux.tux = { };
        den.default.includes = [ den.provides.define-user ];
        den.schema.home.includes = [ den.batteries.specialisations ];
        den.aspects.dark.homeManager.home.sessionVariables.DARK = "dark";
        den.homes.x86_64-linux.tux.specialisations.dark.includes = [ den.aspects.dark ];
        expr =
          let
            c = config.flake.homeConfigurations.tux.config;
          in
          {
            spec = c.specialisation.dark.configuration.home.sessionVariables.DARK;
            base = c.home.sessionVariables.DARK or "<absent>";
          };
        expected = {
          spec = "dark";
          base = "<absent>";
        };
      }
    );

    test-darwin-user-specialisation = denTest (
      { den, apple, ... }:
      {
        den.hosts.aarch64-darwin.apple.users.tux = { };
        den.schema.host.includes = [ den.batteries.specialisations ];
        den.schema.user.includes = [ den.batteries.specialisations ];
        den.aspects.dark.homeManager.home.sessionVariables.DARK = "dark";
        den.hosts.aarch64-darwin.apple.users.tux.specialisations.dark.includes = [ den.aspects.dark ];
        expr = {
          spec = apple.home-manager.users.tux.specialisation.dark.configuration.home.sessionVariables.DARK;
          base = apple.home-manager.users.tux.home.sessionVariables.DARK or "<absent>";
        };
        expected = {
          spec = "dark";
          base = "<absent>";
        };
      }
    );

  };
}
