# The built-in `external` class: a machine den describes but never builds. Its
# facts reach the homes on it, it has no OS output, landing or nh app, and asking
# den to instantiate it is refused by name. Unknown classes and the
# `intoAttr = [ ]` form are unchanged.
{
  denTest,
  lib,
  inputs,
  ...
}:
let
  facts = {
    den.schema.host.options.isGraphical = lib.mkOption {
      type = lib.types.bool;
      default = false;
    };
  };
  base = den: {
    den.default.includes = [
      den.batteries.hostname
      den.batteries.define-user
      den.batteries.primary-user
      (den.batteries.user-shell "zsh")
    ];
    den.aspects.gui.homeManager.home.sessionVariables.GUI = "yes";
    den.aspects.tux.homeManager =
      {
        osConfig ? "<no-arg>",
        ...
      }:
      {
        home.username = "tux";
        home.homeDirectory = "/home/tux";
        home.sessionVariables.OSC = if osConfig == null then "null" else "set";
      };
    den.aspects.tux.includes = [
      (
        { host, ... }:
        {
          homeManager.home.sessionVariables = {
            G = builtins.toJSON (host.isGraphical or "absent");
            C = host.class or "absent";
            N = host.name or "absent";
            S = host.system or "absent";
          };
          includes = lib.optional (host.isGraphical or false) den.aspects.gui;
        }
      )
      {
        os.environment.variables.FROM_USER_OS = "1";
        nixos.environment.variables.FROM_USER_NIXOS = "1";
      }
    ];
    den.aspects.work = {
      os.environment.variables.FROM_HOST_OS = "1";
      nixos.environment.variables.FROM_HOST_NIXOS = "1";
    };
  };
  hostKeys =
    den:
    builtins.length (
      builtins.filter (lib.hasPrefix "host:") (builtins.attrNames den.__fleet.fleet.landing)
    );
  outputsOf =
    config:
    lib.filterAttrs (_: v: v != [ ]) (
      lib.genAttrs [ "nixosConfigurations" "darwinConfigurations" "systemConfigs" ] (
        k: builtins.attrNames (config.flake.${k} or { })
      )
    );
  homeSv =
    config:
    let
      v = config.flake.homeConfigurations."tux@work".config.home.sessionVariables;
    in
    lib.genAttrs [
      "G"
      "C"
      "N"
      "S"
      "GUI"
      "OSC"
      "FROM_USER_OS"
      "FROM_USER_NIXOS"
    ] (k: v.${k} or "<unset>");
  homeExpected = {
    G = "true";
    C = "external";
    N = "work";
    S = "x86_64-linux";
    GUI = "yes";
    OSC = "null";
    FROM_USER_OS = "<unset>";
    FROM_USER_NIXOS = "<unset>";
  };
  # One class's view of a host, as os-class-custom.nix evaluates it.
  classView =
    den: cls: host:
    (lib.evalModules {
      modules =
        (den.lib.aspects.resolve cls (den.lib.resolveEntity "host" { inherit host; })).imports
        ++ [ { config._module.freeformType = lib.types.lazyAttrsOf lib.types.anything; } ];
    }).config;
  # The value to WHNF and one level down: a whole-host deepSeq follows
  # `users.<u>.host` back to the host and never ends.
  forceOne =
    v:
    builtins.seq v (
      if builtins.isAttrs v then
        builtins.foldl' (a: x: builtins.seq x a) "ok" (builtins.attrValues v)
      else if builtins.isList v then
        builtins.foldl' (a: x: builtins.seq x a) "ok" v
      else
        "ok"
    );
  # The built-in class: no den.classes declaration, no intoAttr.
  ext = {
    den.hosts.x86_64-linux.work = {
      class = "external";
      isGraphical = true;
      users.tux = { };
    };
    den.homes.x86_64-linux."tux@work" = { };
  };
  # A topology that instantiates every host, as in mainmodule-ancestor-kind.nix.
  instantiateAll =
    { den, ... }:
    let
      inherit (den.lib.policy) resolve instantiate;
    in
    {
      den.schema.environment.isEntity = true;
      den.schema.host.parent = "environment";
      den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
      den.policies.test-env-walk =
        { system, ... }:
        [
          (resolve.to "environment" {
            environment = {
              name = "prod";
              aspect = den.aspects.prod-env;
            };
          })
        ];
      den.policies.test-env-to-host =
        { environment, ... }:
        lib.concatMap (host: [
          (resolve.to "host" { inherit host; })
          (instantiate host)
        ]) (builtins.attrValues (den.hosts.x86_64-linux or { }));
      den.schema.flake-system.includes = [ den.policies.test-env-walk ];
      den.schema.environment.includes = [ den.policies.test-env-to-host ];
      den.aspects.prod-env.nixos = { };
    };
  pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
in
{
  flake.tests.external-host-class = {

    test-class-builtin = denTest (
      { den, ... }:
      {
        expr = den.classes ? external && !den.classes.external.receivesOs;
        expected = true;
      }
    );

    test-no-output-facts-reach-home = denTest (
      { config, den, ... }:
      {
        imports = [
          facts
          (base den)
          ext
        ];
        expr = {
          outputs = outputsOf config;
          intoAttr = config.den.hosts.x86_64-linux.work.intoAttr;
          hostKeys = hostKeys den;
          keyOf = den.__fleet.fleet.keyOf config.den.hosts.x86_64-linux.work;
          home = homeSv config;
        };
        expected = {
          outputs = { };
          intoAttr = [ ];
          hostKeys = 0;
          keyOf = null;
          home = homeExpected;
        };
      }
    );

    # Every attribute of the host forces, with no input it lacks.
    test-host-inspectable = denTest (
      { config, ... }:
      {
        imports = [
          facts
          ext
        ];
        expr =
          let
            h = config.den.hosts.x86_64-linux.work;
          in
          {
            forced = lib.all (v: v == "ok") (map forceOne (builtins.attrValues h));
            names = lib.all (n: h ? ${n}) [
              "intoAttr"
              "instantiate"
              "home-manager"
              "hjem"
              "nix-maid"
              "wsl"
              "isGraphical"
            ];
          };
        expected = {
          forced = true;
          names = true;
        };
      }
    );

    test-explicit-intoattr-refused = denTest (
      { config, den, ... }:
      {
        imports = [
          facts
          (base den)
        ];
        den.hosts.x86_64-linux.work = {
          class = "external";
          intoAttr = [
            "nixosConfigurations"
            "work"
          ];
        };
        expr = builtins.attrNames (config.flake.nixosConfigurations or { });
        expectedError.type = "ThrownError";
        expectedError.msg = "Remove the host's explicit intoAttr";
      }
    );

    # Refused before any landing entry exists, so it is never a landing root.
    test-instantiate-refused = denTest (
      { den, ... }:
      {
        imports = [
          facts
          (base den)
          instantiateAll
        ];
        den.default.nixos = {
          boot.loader.grub.enable = false;
          fileSystems."/" = {
            device = "/dev/null";
            fsType = "auto";
          };
        };
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.work.class = "external";
        expr = builtins.attrNames den.__fleet.fleet.landing;
        expectedError.type = "ThrownError";
        expectedError.msg = "Keep external hosts out of a custom topology's instantiate";
      }
    );

    # Only an external spec is refused, so building an ordinary effect leaves id_hash unforced.
    test-instantiate-effect-leaves-idhash-unforced = denTest (
      { den, ... }:
      {
        expr = builtins.isAttrs (
          den.lib.policy.instantiate {
            class = "nixos";
            id_hash = throw "id_hash forced";
          }
        );
        expected = true;
      }
    );

    test-same-name-keyof = denTest (
      { config, den, ... }:
      {
        imports = [
          facts
          (base den)
          ext
        ];
        den.hosts.aarch64-linux.work.users.tux = { };
        expr = {
          outputs = outputsOf config;
          hostKeys = hostKeys den;
          keyOfExt = den.__fleet.fleet.keyOf config.den.hosts.x86_64-linux.work;
          keyOfBuilt = den.__fleet.fleet.keyOf config.den.hosts.aarch64-linux.work != null;
          home = homeSv config;
        };
        expected = {
          outputs.nixosConfigurations = [ "work" ];
          hostKeys = 1;
          keyOfExt = null;
          keyOfBuilt = true;
          home = homeExpected;
        };
      }
    );

    # Walked explicitly: no os content, and no battery output in the nixos view.
    test-no-os-content-no-os-batteries = denTest (
      { config, den, ... }:
      {
        imports = [
          facts
          (base den)
          ext
        ];
        expr =
          let
            h = config.den.hosts.x86_64-linux.work;
            e = classView den "external" h;
            n = classView den "nixos" h;
          in
          {
            extOs = e.environment.variables or { };
            nixosEnv = n.environment.variables or { };
            nixosUsers = n.users or "<unset>";
            nixosHostName = n.networking or "<unset>";
          };
        expected = {
          extOs = { };
          nixosEnv.FROM_HOST_NIXOS = "1";
          nixosUsers = "<unset>";
          nixosHostName = "<unset>";
        };
      }
    );

    test-nh-skips-external = denTest (
      { den, ... }:
      {
        imports = [
          facts
          ext
        ];
        den.hosts.x86_64-linux.igloo = { };
        expr = map (a: a.name) (den.lib.nh.hostApps { } pkgs);
        expected = [ "igloo" ];
      }
    );

    test-control-nixos-host = denTest (
      { config, den, ... }:
      {
        imports = [
          facts
          (base den)
        ];
        den.hosts.x86_64-linux.work = {
          isGraphical = true;
          users.tux = { };
        };
        den.homes.x86_64-linux."tux@work" = { };
        expr =
          let
            c = config.flake.nixosConfigurations.work.config;
          in
          {
            outputs = outputsOf config;
            hostKeys = hostKeys den;
            inherit (homeSv config) C OSC;
            hostName = c.networking.hostName;
            tux = c.users.users ? tux;
            os = c.environment.variables.FROM_HOST_OS or "<unset>";
            hmModule = builtins.deepSeq config.den.hosts.x86_64-linux.work.home-manager.module "forced";
          };
        expected = {
          outputs.nixosConfigurations = [ "work" ];
          hostKeys = 1;
          C = "nixos";
          OSC = "set";
          hostName = "work";
          tux = true;
          os = "1";
          hmModule = "forced";
        };
      }
    );

    test-control-unknown-class-noattr = denTest (
      { config, den, ... }:
      {
        imports = [
          facts
          (base den)
        ];
        den.classes.foo.description = "foo";
        den.hosts.x86_64-linux.work = {
          class = "foo";
          intoAttr = [ ];
        };
        den.homes.x86_64-linux."tux@work" = { };
        expr = {
          outputs = outputsOf config;
          hostKeys = hostKeys den;
          inherit (homeSv config) C;
        };
        expected = {
          outputs = { };
          hostKeys = 0;
          C = "foo";
        };
      }
    );

    test-control-explicit-noattr = denTest (
      { config, den, ... }:
      {
        imports = [
          facts
          (base den)
        ];
        den.hosts.x86_64-linux.work = {
          class = "external";
          intoAttr = [ ];
          isGraphical = true;
          users.tux = { };
        };
        den.homes.x86_64-linux."tux@work" = { };
        expr = {
          outputs = outputsOf config;
          hostKeys = hostKeys den;
          home = homeSv config;
        };
        expected = {
          outputs = { };
          hostKeys = 0;
          home = homeExpected;
        };
      }
    );

    test-control-nixos-noattr = denTest (
      { config, den, ... }:
      {
        imports = [
          facts
          (base den)
        ];
        den.hosts.x86_64-linux.work = {
          intoAttr = [ ];
          isGraphical = true;
          users.tux = { };
        };
        den.homes.x86_64-linux."tux@work" = { };
        expr = {
          outputs = outputsOf config;
          hostKeys = hostKeys den;
          home = homeSv config;
          nh = map (a: a.name) (den.lib.nh.hostApps { } pkgs);
        };
        expected = {
          outputs = { };
          hostKeys = 0;
          home = homeExpected // {
            C = "nixos";
          };
          nh = [ "work" ];
        };
      }
    );
  };

  # Cells whose EvalError tryEval can't catch; `just ci-deep` runs them.
  flake.tests.external-host-class-nix-unit = {

    test-control-unknown-class-default-fails = denTest (
      { config, ... }:
      {
        imports = [ facts ];
        den.classes.foo.description = "foo";
        den.hosts.x86_64-linux.work.class = "foo";
        expr = config.den.hosts.x86_64-linux.work.intoAttr;
        expectedError.type = "EvalError";
        # CI colours the attribute name; tolerate the codes without matching fooModules.
        expectedError.msg = "attribute '[^']*foo([^A-Za-z'][^']*)?' missing";
      }
    );

    test-control-unknown-class-hm-module-fails = denTest (
      { config, ... }:
      {
        imports = [ facts ];
        den.classes.foo.description = "foo";
        den.hosts.x86_64-linux.work = {
          class = "foo";
          intoAttr = [ ];
        };
        expr = builtins.deepSeq config.den.hosts.x86_64-linux.work.home-manager.module "forced";
        expectedError.type = "EvalError";
        expectedError.msg = "attribute '[^']*fooModules[^']*' missing";
      }
    );
  };
}
