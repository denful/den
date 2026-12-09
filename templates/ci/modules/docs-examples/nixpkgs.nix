# The examples in docs/src/content/docs/packages-and-outputs/nixpkgs.mdx. Each overlay adds
# a plain string attribute, so a check reads the package set without building.
{
  denTest,
  inputs,
  lib,
  ...
}:
let
  marker = name: _final: _prev: { ${name} = name; };

  # Exposes each host's and home's final `pkgs` as `probePkgs`; keyed, so the
  # module lands once however many scopes include it.
  probeModule = {
    key = "docs-nixpkgs/probe";
    options.probePkgs = lib.mkOption { type = lib.types.raw; };
    imports = [
      (
        { pkgs, ... }:
        {
          probePkgs = pkgs;
        }
      )
    ];
  };
  t =
    module:
    denTest {
      imports = [
        {
          den.default.nixos.imports = [ probeModule ];
          den.default.homeManager.imports = [ probeModule ];
        }
        module
      ];
    };

  # The guide's quirk recipe, with a local overlay in place of rust-overlay.
  quirkRecipe =
    { den, ... }:
    {
      den.quirks.nixpkgs-overlays.description = "nixpkgs overlays collected from aspects";

      den.aspects.rust.nixpkgs-overlays = _: [ (marker "rust-tools") ];

      den.aspects.nixpkgs-overlays = {
        os =
          { nixpkgs-overlays, lib, ... }:
          {
            nixpkgs.overlays = lib.unique nixpkgs-overlays;
          };
        homeManager =
          { nixpkgs-overlays, lib, ... }:
          {
            nixpkgs.overlays = lib.unique nixpkgs-overlays;
          };
      };
      den.default.includes = [ den.aspects.nixpkgs-overlays ];
    };

  # Steps 2 and 3 of the worked example. Stand-ins: `local` for the
  # withSystem overlay, `modifications` for ./overlays/modifications.nix,
  # `rust-tools` for fenix.
  fleetRecipe =
    { den, lib, ... }:
    let
      config.allowUnfree = true;
    in
    {
      den.quirks.nixpkgs-overlays.description = "nixpkgs overlays collected from aspects";

      den.aspects.nixpkgs = {
        nixpkgs-overlays = _: [
          (marker "local")
          (marker "modifications")
        ];

        os =
          { nixpkgs-overlays, lib, ... }:
          {
            nixpkgs = {
              inherit config;
              overlays = lib.unique nixpkgs-overlays;
            };
          };

        homeManager =
          {
            host,
            nixpkgs-overlays,
            lib,
            ...
          }:
          lib.mkIf (!host.sharedHomePkgs) {
            nixpkgs = {
              inherit config;
              overlays = lib.unique nixpkgs-overlays;
            };
          };
      };
      den.default.includes = [ den.aspects.nixpkgs ];

      den.aspects.rust.nixpkgs-overlays = _: [ (marker "rust-tools") ];
    };

  # Step 4 of the worked example.
  sharedPkgsRecipe =
    { den, lib, ... }:
    {
      den.schema.host = {
        includes = [ den.aspects.home-manager-shared ];

        options.sharedHomePkgs = lib.mkOption {
          type = lib.types.bool;
          default = false;
        };
      };

      den.aspects.home-manager-shared.os =
        { host, ... }:
        {
          home-manager.useGlobalPkgs = host.sharedHomePkgs;
          home-manager.useUserPackages = true;
        };

      den.policies.project-user-overlays =
        { user, host, ... }:
        lib.optionals host.sharedHomePkgs [
          (den.lib.policy.pipe.from "nixpkgs-overlays" [ den.lib.policy.pipe.expose ])
        ];
      den.schema.user.includes = [ den.policies.project-user-overlays ];
    };

  sharedPkgsCase =
    shared:
    t (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        imports = [
          quirkRecipe
          sharedPkgsRecipe
        ];
        den.hosts.x86_64-linux.igloo = {
          sharedHomePkgs = shared;
          users.tux = { };
        };
        den.aspects.tux.includes = [ den.aspects.rust ];
        expr = {
          global = igloo.home-manager.useGlobalPkgs;
          host = igloo.probePkgs.rust-tools or null;
          home = tuxHm.probePkgs.rust-tools or null;
        };
        expected = {
          global = shared;
          host = if shared then "rust-tools" else null;
          home = "rust-tools";
        };
      }
    );
in
{
  flake.tests.docs-nixpkgs = {
    test-overlay-on-every-host = t (
      {
        den,
        igloo,
        iceberg,
        tuxHm,
        ...
      }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg = { };
        den.aspects.my-overlays.os.nixpkgs.overlays = [ (marker "my-tool") ];
        den.schema.host.includes = [ den.aspects.my-overlays ];
        expr = {
          host = igloo.probePkgs.my-tool or null;
          other-host = iceberg.probePkgs.my-tool or null;
          home = tuxHm.probePkgs.my-tool or null;
        };
        expected = {
          host = "my-tool";
          other-host = "my-tool";
          home = null;
        };
      }
    );

    test-den-leaves-use-global-pkgs-unset = t (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        # Only Home Manager's own default (nixos/common.nix) defines it.
        expr =
          map
            (d: {
              hm = lib.hasSuffix "/nixos/common.nix" d.file;
              inherit (d) value;
            })
            config.flake.nixosConfigurations.igloo.options.home-manager.useGlobalPkgs.definitionsWithLocations;
        expected = [
          {
            hm = true;
            value = false;
          }
        ];
      }
    );

    test-insecure-names-merge-on-host = t (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.includes = [ (den.batteries.insecure [ "openssl-1.1.1w" ]) ];
        den.aspects.tux.includes = [ (den.batteries.insecure [ "python-2.7.18" ]) ];
        expr = lib.sort (a: b: a < b) igloo.nixpkgs.config.permittedInsecurePackages;
        expected = [
          "openssl-1.1.1w"
          "python-2.7.18"
        ];
      }
    );

    test-global-pkgs-shares-host-overlays = t (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.nixos = {
          home-manager.useGlobalPkgs = true;
          nixpkgs.overlays = [ (marker "from-host") ];
        };
        expr = tuxHm.probePkgs.from-host or null;
        expected = "from-host";
      }
    );

    test-quirk-overlays-reach-host-and-home = t (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        imports = [ quirkRecipe ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.includes = [ den.aspects.rust ];
        den.aspects.tux.includes = [ den.aspects.rust ];
        expr = {
          host = igloo.probePkgs.rust-tools or null;
          home = tuxHm.probePkgs.rust-tools or null;
        };
        expected = {
          host = "rust-tools";
          home = "rust-tools";
        };
      }
    );

    test-quirk-overlay-absent-without-aspect = t (
      { den, igloo, ... }:
      {
        imports = [ quirkRecipe ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        expr = igloo.probePkgs.rust-tools or null;
        expected = null;
      }
    );

    test-global-pkgs-ignores-home-overlays = t (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.nixos.home-manager.useGlobalPkgs = true;
        den.aspects.tux.homeManager.nixpkgs.overlays = [ (marker "from-home") ];
        expr = {
          applied = tuxHm.probePkgs.from-home or null;
          warned = builtins.any (lib.hasInfix "useGlobalPkgs") igloo.warnings;
        };
        expected = {
          applied = null;
          warned = true;
        };
      }
    );

    test-second-set-as-pkgs-attribute = t (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.unstable-packages.os.nixpkgs.overlays = [
          (final: _prev: {
            unstable = import inputs.nixpkgs {
              inherit (final.stdenv.hostPlatform) system;
              inherit (final) config;
            };
          })
        ];
        den.schema.host.includes = [ den.aspects.unstable-packages ];
        den.aspects.igloo.includes = [ (den.batteries.unfree [ "unrar" ]) ];
        expr = {
          hasHello = igloo.probePkgs.unstable ? hello;
          unrarAllowed = igloo.probePkgs.unstable.config.allowUnfreePredicate { pname = "unrar"; };
        };
        expected = {
          hasHello = true;
          unrarAllowed = true;
        };
      }
    );

    test-second-set-as-module-argument = t (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      let
        unstableFor =
          { pkgs, ... }:
          {
            _module.args.unstable = import inputs.nixpkgs { inherit (pkgs.stdenv.hostPlatform) system; };
          };
      in
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.pkgs-unstable = {
          os = unstableFor;
          homeManager = unstableFor;
        };
        den.default.includes = [ den.aspects.pkgs-unstable ];
        den.aspects.igloo.nixos =
          { unstable, ... }:
          {
            environment.etc.helix.text = unstable.hello.pname;
          };
        den.aspects.tux.homeManager =
          { unstable, ... }:
          {
            home.file.helix.text = unstable.hello.pname;
          };
        expr = {
          host = igloo.environment.etc.helix.text;
          home = tuxHm.home.file.helix.text;
        };
        expected = {
          host = "hello";
          home = "hello";
        };
      }
    );

    test-instantiate-on-host = t (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = {
          users.tux = { };
          instantiate =
            args:
            inputs.nixpkgs.lib.nixosSystem (
              args // { modules = args.modules ++ [ { environment.etc.channel.text = "custom"; } ]; }
            );
        };
        expr = igloo.environment.etc.channel.text;
        expected = "custom";
      }
    );

    test-instantiate-on-aspect-ignored = t (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.instantiate = _: throw "aspect instantiate was used";
        expr = builtins.isString igloo.system.stateVersion;
        expected = true;
      }
    );

    test-unfree-names-merge-on-host = t (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.includes = [ (den.batteries.unfree [ "unrar" ]) ];
        den.aspects.tux.includes = [ (den.batteries.unfree [ "drawio" ]) ];
        expr = map igloo.nixpkgs.config.allowUnfreePredicate [
          { pname = "unrar"; }
          { pname = "drawio"; }
          { pname = "other"; }
        ];
        expected = [
          true
          true
          false
        ];
      }
    );

    test-channel-picked-by-name = t (
      { den, config, ... }:
      let
        tagged =
          tag: args:
          inputs.nixpkgs.lib.nixosSystem (
            args // { modules = args.modules ++ [ { environment.etc.channel.text = tag; } ]; }
          );
        # Stand-in for a release's Home Manager module: the real one, tagged.
        taggedHm = tag: {
          imports = [ inputs.home-manager.nixosModules.home-manager ];
          environment.etc.hm.text = tag;
        };
        channels = {
          nixos-stable = {
            nixosSystem = tagged "stable";
            hmModule = taggedHm "stable";
          };
          nixos-unstable = {
            nixosSystem = tagged "unstable";
            hmModule = taggedHm "unstable";
          };
        };
        etcOf = n: f: config.flake.nixosConfigurations.${n}.config.environment.etc.${f}.text;
      in
      {
        den.schema.host =
          { config, lib, ... }:
          {
            options.channel = lib.mkOption {
              type = lib.types.enum (builtins.attrNames channels);
              default = "nixos-unstable";
            };
            config = {
              instantiate = lib.mkDefault channels.${config.channel}.nixosSystem;
              home-manager.module = lib.mkDefault channels.${config.channel}.hmModule;
            };
          };
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.hosts.x86_64-linux.iceberg = {
          users.tux = { };
          channel = "nixos-stable";
        };
        expr =
          map
            (n: [
              (etcOf n "channel")
              (etcOf n "hm")
            ])
            [
              "igloo"
              "iceberg"
            ];
        expected = [
          [
            "unstable"
            "unstable"
          ]
          [
            "stable"
            "stable"
          ]
        ];
      }
    );

    test-module-argument-standalone-home = t (
      { den, config, ... }:
      let
        unstableFor =
          { pkgs, ... }:
          {
            _module.args.unstable = import inputs.nixpkgs { inherit (pkgs.stdenv.hostPlatform) system; };
          };
      in
      {
        den.default.includes = [
          den._.define-user
          den.aspects.pkgs-unstable
        ];
        den.homes.x86_64-linux.tux = { };
        den.aspects.pkgs-unstable = {
          os = unstableFor;
          homeManager = unstableFor;
        };
        den.aspects.tux.homeManager =
          { unstable, ... }:
          {
            home.file.helix.text = unstable.hello.pname;
          };
        expr = config.flake.homeConfigurations.tux.config.home.file.helix.text;
        expected = "hello";
      }
    );

    test-worked-example-steps-2-3 = t (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        imports = [
          fleetRecipe
          sharedPkgsRecipe
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.tux.includes = [ den.aspects.rust ];
        expr = {
          host = map (n: igloo.probePkgs.${n} or null) [
            "local"
            "modifications"
            "rust-tools"
          ];
          home = map (n: tuxHm.probePkgs.${n} or null) [
            "local"
            "modifications"
            "rust-tools"
          ];
        };
        expected = {
          host = [
            "local"
            "modifications"
            null
          ];
          home = [
            "local"
            "modifications"
            "rust-tools"
          ];
        };
      }
    );

    test-user-overlays-projected-to-shared-host = sharedPkgsCase true;
    test-user-overlays-stay-in-own-home-pkgs = sharedPkgsCase false;

    # "Own pkgs" tab: a host user's homeManager overlay reaches only that home.
    test-home-own-pkgs-overlay = t (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.tux.homeManager.nixpkgs.overlays = [ (marker "from-home") ];
        expr = {
          home = tuxHm.probePkgs.from-home or null;
          host = igloo.probePkgs.from-home or null;
        };
        expected = {
          home = "from-home";
          host = null;
        };
      }
    );

    # "A host's overlays never reach a standalone home, even one named user@host."
    test-host-overlay-not-in-bound-home = t (
      { den, config, ... }:
      {
        den.default.includes = [ den._.define-user ];
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo.nixos.nixpkgs.overlays = [ (marker "from-host") ];
        den.homes.x86_64-linux."tux@igloo" = { };
        expr = config.flake.homeConfigurations."tux@igloo".config.probePkgs.from-host or null;
        expected = null;
      }
    );

    test-standalone-home-pkgs = t (
      { den, config, ... }:
      {
        den.default.includes = [ den._.define-user ];
        den.homes.x86_64-linux.tux.pkgs = import inputs.nixpkgs {
          system = "x86_64-linux";
          overlays = [ (marker "base") ];
        };
        den.aspects.tux.homeManager.nixpkgs.overlays = [ (marker "on-top") ];
        expr =
          let
            p = config.flake.homeConfigurations.tux.config.probePkgs;
          in
          {
            base = p.base or null;
            on-top = p.on-top or null;
          };
        expected = {
          base = "base";
          on-top = "on-top";
        };
      }
    );
  };

  # tryEval cannot catch a TypeError, so only `just ci-deep` judges this cell.
  flake.tests.docs-nixpkgs-nix-unit = {
    test-unwrapped-quirk-overlay-fails = t (
      { den, igloo, ... }:
      {
        imports = [ quirkRecipe ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.nixpkgs-overlays = [ (marker "unwrapped") ];
        expectedError = {
          type = "TypeError";
          # nix colours "a set", so the pattern stops before it.
          msg = "attempt to call something which is not a function but";
        };
        expr = igloo.probePkgs.unwrapped;
      }
    );
  };
}
