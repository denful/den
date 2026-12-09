# Backs docs/src/content/docs/packages-and-outputs/flake-outputs.mdx (the sections without
# flake-parts). Cells evaluate the printed modules on den's real defaults
# (plain evalModules, no denTest, no flake-parts).
{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        { den.default.nixos.system.stateVersion = "25.11"; }
      ]
      ++ modules;
    }).config;
  try =
    v:
    let
      r = builtins.tryEval (builtins.deepSeq v v);
    in
    if r.success then r.value else "THREW";
  names = builtins.attrNames;
  outputs =
    { inputs, ... }:
    {
      imports = with inputs.den.flakeOutputs; [
        packages
        apps
        devShells
      ];
    };
  tools =
    { den, ... }:
    {
      den.aspects.tools = {
        packages =
          { pkgs, ... }:
          {
            inherit (pkgs) hello;
          };
        apps =
          { pkgs, lib, ... }:
          {
            hello = {
              type = "app";
              program = lib.getExe pkgs.hello;
            };
          };
        devShells =
          { pkgs, ... }:
          {
            default = pkgs.mkShell { packages = [ pkgs.hello ]; };
          };
      };
    };
  marker =
    name:
    { pkgs, ... }:
    {
      ${name} = pkgs.writeText name name;
    };
in
{
  flake.tests.docs-flake-outputs = {
    test-quick-start = {
      expr =
        let
          cfg = evaluate [
            outputs
            tools
            (
              { den, ... }:
              {
                den.systems = [
                  "x86_64-linux"
                  "aarch64-linux"
                ];
                den.schema.flake-system.includes = [ den.aspects.tools ];
              }
            )
          ];
        in
        {
          packages = lib.mapAttrs (_: names) cfg.flake.packages;
          apps = lib.mapAttrs (_: names) cfg.flake.apps;
          devShells = lib.mapAttrs (_: names) cfg.flake.devShells;
        };
      expected = {
        packages = {
          aarch64-linux = [ "hello" ];
          x86_64-linux = [ "hello" ];
        };
        apps = {
          aarch64-linux = [ "hello" ];
          x86_64-linux = [ "hello" ];
        };
        devShells = {
          aarch64-linux = [ "default" ];
          x86_64-linux = [ "default" ];
        };
      };
    };

    test-no-option-no-output = {
      expr =
        let
          cfg = evaluate [
            tools
            (
              { den, ... }:
              {
                den.systems = [ "x86_64-linux" ];
                den.schema.flake-system.includes = [ den.aspects.tools ];
              }
            )
          ];
        in
        try (cfg.flake ? packages);
      expected = false;
    };

    test-collection-sites = {
      expr =
        let
          cfg = evaluate [
            outputs
            (
              { den, ... }:
              {
                den.hosts.x86_64-linux.igloo.users.tux = { };
                den.hosts.aarch64-linux.hidden.intoAttr = [ ];
                den.homes.aarch64-linux.solo = { };
                den.aspects.igloo.packages = marker "from-host";
                den.aspects.tux.packages = marker "from-user";
                den.default.packages = marker "from-default";
                den.aspects.solo.packages = marker "from-home";
                den.aspects.hidden.packages = marker "from-hidden";
                den.aspects.root-only.packages = marker "from-flake-root";
                den.schema.flake.includes = [ den.aspects.root-only ];
                den.aspects.never-included.packages = marker "from-nowhere";
              }
            )
          ];
        in
        lib.mapAttrs (_: names) cfg.flake.packages;
      expected = {
        aarch64-linux = [
          "from-default"
          "from-home"
        ];
        x86_64-linux = [
          "from-default"
          "from-host"
          "from-user"
        ];
      };
    };

    test-registered-flake-kinds = {
      expr =
        let
          s = (evaluate [ ]).den.schema;
        in
        builtins.filter (k: lib.hasPrefix "flake" k || k == "default") (names s);
      expected = [
        "default"
        "flake"
        "flake-parts"
        "flake-system"
      ];
    };

    test-module-arguments = {
      expr =
        let
          cfg = evaluate [
            outputs
            (
              { den, ... }:
              {
                den.systems = [ "x86_64-linux" ];
                den.aspects.probe.packages =
                  args@{ pkgs, ... }:
                  {
                    probe = pkgs.writeText "probe" (
                      builtins.toJSON {
                        args = names args;
                        unfree = pkgs.config.allowUnfree or false;
                      }
                    );
                  };
                den.schema.flake-system.includes = [ den.aspects.probe ];
              }
            )
          ];
        in
        builtins.fromJSON (builtins.unsafeDiscardStringContext cfg.flake.packages.x86_64-linux.probe.text);
      expected = {
        args = [
          "_class"
          "_prefix"
          "config"
          "lib"
          "options"
          "pkgs"
          "specialArgs"
        ];
        unfree = false;
      };
    };

    test-parametric-and-per-host = {
      expr =
        let
          cfg = evaluate [
            outputs
            (
              { den, config, ... }:
              {
                den.hosts.x86_64-linux.igloo = { };
                den.hosts.x86_64-linux.iceberg = { };
                den.aspects.nh-tool.packages =
                  { host }:
                  { pkgs, ... }:
                  {
                    "sw-${host.name}" = pkgs.writeText "sw-${host.name}" host.name;
                  };
                den.schema.host.includes = [ den.aspects.nh-tool ];
                den.default.packages =
                  { host }:
                  { pkgs, ... }:
                  {
                    "${host.name}-vm" = config.flake.nixosConfigurations.${host.name}.config.system.build.vm;
                  };
              }
            )
          ];
        in
        names cfg.flake.packages.x86_64-linux;
      expected = [
        "iceberg-vm"
        "igloo-vm"
        "sw-iceberg"
        "sw-igloo"
      ];
    };

    test-legacy-packages-deep-merge = {
      expr =
        let
          cfg = evaluate [
            (
              { inputs, ... }:
              {
                imports = [ inputs.den.flakeOutputs.legacyPackages ];
              }
            )
            (
              { den, ... }:
              {
                den.systems = [ "x86_64-linux" ];
                den.aspects.img-a.legacyPackages =
                  { pkgs, ... }:
                  {
                    images.a = pkgs.writeText "a" "a";
                  };
                den.aspects.img-b.legacyPackages =
                  { pkgs, ... }:
                  {
                    images.b = pkgs.writeText "b" "b";
                  };
                den.schema.flake-system.includes = [
                  den.aspects.img-a
                  den.aspects.img-b
                ];
              }
            )
          ];
        in
        names cfg.flake.legacyPackages.x86_64-linux.images;
      expected = [
        "a"
        "b"
      ];
    };

    # The flake class is collected from the flake and flake-system scopes only.
    test-flake-class-scopes = {
      expr =
        let
          cfg = evaluate [
            (
              { den, ... }:
              {
                den.hosts.x86_64-linux.igloo.users.tux = { };
                den.aspects.root.flake.flake.fromRoot = 1;
                den.schema.flake.includes = [ den.aspects.root ];
                den.aspects.sys.flake.flake.fromSystem = 1;
                den.schema.flake-system.includes = [ den.aspects.sys ];
                den.aspects.igloo.flake.flake.fromHost = 1;
                den.aspects.tux.flake.flake.fromUser = 1;
                den.aspects.per-host.flake =
                  { host }:
                  {
                    flake.perHost.${host.name} = 1;
                  };
                den.schema.host.includes = [ den.aspects.per-host ];
              }
            )
          ];
        in
        builtins.filter (
          k:
          builtins.elem k [
            "fromRoot"
            "fromSystem"
            "fromHost"
            "fromUser"
            "perHost"
          ]
        ) (names cfg.flake);
      expected = [
        "fromRoot"
        "fromSystem"
      ];
    };

    test-flake-class-merge-depth = {
      expr =
        map
          (
            declared:
            (evaluate [
              (
                { den, lib, ... }:
                {
                  den.aspects.one.flake.flake = {
                    images.a = 1;
                    deploy.nodes.a = 1;
                  };
                  den.aspects.two.flake.flake = {
                    images.b = 2;
                    deploy.nodes.b = 2;
                  };
                  den.schema.flake.includes = [
                    den.aspects.one
                    den.aspects.two
                  ];
                  den.schema.flake.options = lib.optionalAttrs declared {
                    deploy = lib.mkOption {
                      type = lib.types.lazyAttrsOf lib.types.raw;
                      default = { };
                    };
                  };
                }
              )
            ]).flake
          )
          [
            false
            true
          ];
      expected = [
        {
          denful = { };
          deploy.nodes.b = 2;
          images = {
            a = 1;
            b = 2;
          };
        }
        {
          denful = { };
          deploy.nodes.b = 2;
          images = {
            a = 1;
            b = 2;
          };
        }
      ];
    };

    test-flake-class-from-hosts = {
      expr =
        let
          cfg = evaluate [
            (
              { den, lib, ... }:
              {
                den.hosts.x86_64-linux.igloo = { };
                den.hosts.x86_64-linux.iceberg = { };
                den.aspects.deploy.flake.flake.deploy.nodes = lib.mapAttrs (name: host: {
                  hostname = host.name;
                }) den.hosts.x86_64-linux;
                den.schema.flake.includes = [ den.aspects.deploy ];
              }
            )
          ];
        in
        cfg.flake.deploy.nodes;
      expected = {
        iceberg.hostname = "iceberg";
        igloo.hostname = "igloo";
      };
    };

    test-collisions = {
      expr =
        map
          (
            same:
            let
              cfg = evaluate [
                outputs
                (
                  { den, ... }:
                  {
                    den.systems = [ "x86_64-linux" ];
                    den.aspects.a.packages =
                      { pkgs, ... }:
                      {
                        dup = pkgs.hello;
                      };
                    den.aspects.b.packages =
                      { pkgs, ... }:
                      {
                        dup = if same then pkgs.hello else pkgs.cowsay;
                      };
                    den.schema.flake-system.includes = [
                      den.aspects.a
                      den.aspects.b
                    ];
                  }
                )
              ];
            in
            try (lib.getName cfg.flake.packages.x86_64-linux.dup)
          )
          [
            true
            false
          ];
      expected = [
        "hello"
        "THREW"
      ];
    };

    test-own-top-level-attribute-merges = {
      expr =
        map
          (
            declare:
            try
              (evaluate [
                (
                  { lib, ... }:
                  {
                    den.hosts.x86_64-linux.igloo = { };
                    flake.nixosConfigurations.other = "mine";
                  }
                  // lib.optionalAttrs declare {
                    imports = [ inputs.den.flakeOutputs.nixosConfigurations ];
                  }
                )
              ]).flake.nixosConfigurations.other
          )
          [
            false
            true
          ];
      expected = [
        "mine"
        "mine"
      ];
    };

    # den.schema.default is a registered key, not a walked flake scope.
    test-schema-default-not-walked = {
      expr =
        let
          cfg = evaluate [
            outputs
            (
              { den, ... }:
              {
                den.systems = [ "x86_64-linux" ];
                den.aspects.in-default.packages = marker "from-schema-default";
                den.schema.default.includes = [ den.aspects.in-default ];
              }
            )
          ];
        in
        (cfg.flake.packages.x86_64-linux or { }) ? from-schema-default;
      expected = false;
    };

    # Strict mode closes `flake`; den's own outputs then need their declarations.
    test-strict-flake = {
      expr =
        builtins.attrNames
          (evaluate [
            inputs.den.flakeModules.strict
            inputs.den.flakeOutputs.nixosConfigurations
            { den.hosts.x86_64-linux.igloo = { }; }
          ]).flake.nixosConfigurations;
      expected = [ "igloo" ];
    };

    # Two hosts with the same output path.
    test-duplicate-into-attr = {
      expr =
        let
          cfg = evaluate [
            {
              den.hosts.x86_64-linux.igloo = { };
              den.hosts.x86_64-linux.iceberg.intoAttr = [
                "nixosConfigurations"
                "igloo"
              ];
              den.aspects.igloo.nixos.environment.etc.who.text = "igloo";
              den.aspects.iceberg.nixos.environment.etc.who.text = "iceberg";
            }
          ];
        in
        {
          names = names cfg.flake.nixosConfigurations;
          who = cfg.flake.nixosConfigurations.igloo.config.environment.etc.who.text;
        };
      expected = {
        names = [ "igloo" ];
        who = "igloo";
      };
    };
  };
}
