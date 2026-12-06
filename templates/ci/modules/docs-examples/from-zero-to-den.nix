# The stages of docs/src/content/docs/guides/from-zero-to-den.mdx. ./_from-zero-to-den is the
# reader's directory: the two installer files, unchanged, a second machine's under hosts/iceberg,
# and Stage 6's modules/den.nix as the guide prints it.
{
  denTest,
  inputs,
  lib,
  ...
}:
let
  dir = ./_from-zero-to-den;
  configuration = dir + "/configuration.nix";
  # True when some definition of `opt` comes from `file`, relative to the reader's directory.
  definedIn = file: opt: builtins.any (lib.hasSuffix "/_from-zero-to-den/${file}") opt.files;
  # `system = null`: pure evaluation has no `builtins.currentSystem`; see minimal-entry-point.nix.
  evalConfig =
    args: import (inputs.nixpkgs + "/nixos/lib/eval-config.nix") (args // { system = null; });
  # The guide's default.nix once `inputs` exist. The guide gets them from with-inputs over npins
  # pins; here the CI flake's inputs stand in. Returns the whole evaluation; the guide's file
  # returns its `.config.flake`.
  entry =
    modules:
    inputs.nixpkgs.lib.evalModules {
      inherit modules;
      specialArgs.inputs = inputs;
    };
  # Stage 1's modules/den.nix, with the channel's eval-config.nix taken from the nixpkgs input.
  stage1 =
    (entry [
      (
        { inputs, ... }:
        {
          imports = [ inputs.den.flakeModule ];
          den.hosts.x86_64-linux.igloo.instantiate = evalConfig;
          den.aspects.igloo.nixos.imports = [ configuration ];
        }
      )
    ]).config;
  # Stage 6, loaded by import-tree as in Stages 4 to 6.
  stage6 = (entry [ (inputs.import-tree (dir + "/modules")) ]).config;
  editorOf =
    cfg:
    lib.findFirst (
      n:
      lib.elem n [
        "vim"
        "helix"
        "nano"
      ]
    ) null (map (p: p.pname or "") cfg.home.packages);
  editorOption = {
    options.editor = lib.mkOption {
      type = lib.types.str;
      default = "nano";
    };
  };
  conflict = {
    type = "ThrownError";
    msg = "conflicting definition";
  };
in
{
  flake.tests.docs-from-zero-to-den = {

    # Stage 0 against Stage 1: Den with no helpers builds the derivation the plain
    # `nix-instantiate '<nixpkgs/nixos>' -A system` builds.
    test-baseline-same-system = {
      expr =
        stage1.flake.nixosConfigurations.igloo.config.system.build.toplevel.drvPath
        == (evalConfig { modules = [ configuration ]; }).config.system.build.toplevel.drvPath;
      expected = true;
    };

    test-baseline-imports-both-files =
      let
        igloo = stage1.flake.nixosConfigurations.igloo;
      in
      {
        expr = {
          configuration = definedIn "configuration.nix" igloo.options.networking.hostName;
          hardware = definedIn "hardware-configuration.nix" igloo.options.fileSystems;
          root = igloo.config.fileSystems."/".device;
        };
        expected = {
          configuration = true;
          hardware = true;
          root = "/dev/disk/by-uuid/0f3a7c2e-igloo-root";
        };
      };

    # Every attribute path the guide tells you to build, read from both entry-point forms:
    # `.config.flake` (the guide's default.nix, a flake's outputs) and `.config` (templates/noflake).
    test-selectors =
      let
        flakeForm = stage6.flake;
        noflakeForm = stage6;
      in
      {
        expr = {
          igloo = flakeForm.nixosConfigurations.igloo.config.networking.hostName;
          iceberg = flakeForm.nixosConfigurations.iceberg.config.networking.hostName;
          toplevel = lib.isDerivation flakeForm.nixosConfigurations.igloo.config.system.build.toplevel;
          home = lib.isDerivation flakeForm.homeConfigurations.tux.activationPackage;
          noflake-igloo = noflakeForm.flake.nixosConfigurations.igloo.config.networking.hostName;
          noflake-top-level = noflakeForm ? nixosConfigurations;
        };
        expected = {
          igloo = "igloo";
          iceberg = "iceberg";
          toplevel = true;
          home = true;
          noflake-igloo = "igloo";
          noflake-top-level = false;
        };
      };

    # Stage 6: each host imports only its own two files.
    test-second-host-files-selected =
      let
        os = host: stage6.flake.nixosConfigurations.${host}.options;
      in
      {
        expr = {
          igloo = definedIn "hardware-configuration.nix" (os "igloo").fileSystems;
          iceberg-own = definedIn "hosts/iceberg/hardware-configuration.nix" (os "iceberg").fileSystems;
          iceberg-igloo-files =
            definedIn "configuration.nix" (os "iceberg").networking.hostName
            || definedIn "hardware-configuration.nix" (os "iceberg").fileSystems;
        };
        expected = {
          igloo = true;
          iceberg-own = true;
          iceberg-igloo-files = false;
        };
      };

    # Stage 6: registry default, host override, and the standalone home built from the registry.
    test-second-host-editors = {
      expr = {
        igloo = editorOf stage6.flake.nixosConfigurations.igloo.config.home-manager.users.tux;
        iceberg = editorOf stage6.flake.nixosConfigurations.iceberg.config.home-manager.users.tux;
        home = editorOf stage6.flake.homeConfigurations.tux.config;
      };
      expected = {
        igloo = "vim";
        iceberg = "helix";
        home = "vim";
      };
    };

    test-second-host-plain-both-conflicts = denTest (
      { den, ... }:
      {
        den.schema.user.imports = [ editorOption ];
        den.users.tux.editor = "vim";
        den.hosts.x86_64-linux.iceberg.users.tux.editor = "helix";
        expr = den.hosts.x86_64-linux.iceberg.users.tux.editor;
        expectedError = conflict;
      }
    );

    # Stage 2: the batteries agree with what configuration.nix already sets.
    test-helpers-merge-with-configuration = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo = {
          includes = [ den.batteries.hostname ];
          nixos =
            { pkgs, ... }:
            {
              imports = [ configuration ];
              environment.systemPackages = [ pkgs.hello ];
            };
        };
        den.aspects.tux.includes = [ den.batteries.define-user ];
        expr = {
          inherit (igloo.networking) hostName;
          inherit (igloo.users.users.tux) isNormalUser extraGroups home;
          packages = builtins.filter (n: n == "vim" || n == "hello") (
            map (p: p.pname or "") igloo.environment.systemPackages
          );
        };
        expected = {
          hostName = "igloo";
          isNormalUser = true;
          extraGroups = [ "wheel" ];
          home = "/home/tux";
          packages = [
            "vim"
            "hello"
          ];
        };
      }
    );

    # Stage 2: a Den host named differently from configuration.nix's hostName conflicts with the
    # battery.
    test-hostname-mismatch-conflicts = denTest (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux.penguin = { };
        den.aspects.penguin = {
          includes = [ den.batteries.hostname ];
          nixos.imports = [ configuration ];
        };
        expr = config.flake.nixosConfigurations.penguin.config.networking.hostName;
        expectedError = conflict;
      }
    );

    # Stage 5.
    test-home-manager = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo = {
          includes = [ den.batteries.hostname ];
          nixos.imports = [ configuration ];
        };
        den.aspects.tux = {
          includes = [
            den.batteries.define-user
            den.batteries.primary-user
          ];
          homeManager =
            { pkgs, ... }:
            {
              home.packages = [ pkgs.htop ];
            };
        };
        expr = {
          wheel = builtins.elem "wheel" igloo.users.users.tux.extraGroups;
          htop = builtins.any (p: (p.pname or "") == "htop") igloo.home-manager.users.tux.home.packages;
        };
        expected = {
          wheel = true;
          htop = true;
        };
      }
    );
  };
}
