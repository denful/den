# The stages of docs/src/content/docs/guides/from-zero-to-den.mdx. Each cell takes the reader's
# two files from ./_from-zero-to-den unchanged. The entry points (`default.nix` with npins,
# with-inputs and import-tree) are outside what a cell can run; the modules they load are here.
{ denTest, lib, ... }:
let
  configuration = ./_from-zero-to-den/configuration.nix;
  # True when some definition of `opt` comes from the file named `name`.
  definedIn = name: opt: builtins.any (lib.hasSuffix "/_from-zero-to-den/${name}") opt.files;
  # Enough of a NixOS host to build its config, for hosts without the reader's files.
  bootable = {
    boot.loader.grub.enable = false;
    fileSystems."/" = {
      device = "/dev/null";
      fsType = "ext4";
    };
  };
  conflict = {
    type = "ThrownError";
    msg = "conflicting definition";
  };
in
{
  flake.tests.docs-from-zero-to-den = {

    # "The smallest Den": both files are imported, and only into the host that imports them.
    test-two-files-imported-and-selected = denTest (
      { den, config, ... }:
      let
        cfg = host: config.flake.nixosConfigurations.${host};
      in
      {
        den.hosts.x86_64-linux = {
          igloo = { };
          iceberg = { };
        };
        den.aspects.igloo.nixos.imports = [ configuration ];
        den.aspects.iceberg.nixos = bootable;
        expr = {
          configuration = definedIn "configuration.nix" (cfg "igloo").options.networking.hostName;
          hardware = definedIn "hardware-configuration.nix" (cfg "igloo").options.fileSystems;
          root = (cfg "igloo").config.fileSystems."/".device;
          iceberg-configuration = definedIn "configuration.nix" (cfg "iceberg").options.networking.hostName;
          iceberg-hardware = definedIn "hardware-configuration.nix" (cfg "iceberg").options.fileSystems;
          iceberg-root = (cfg "iceberg").config.fileSystems."/".device;
        };
        expected = {
          configuration = true;
          hardware = true;
          root = "/dev/disk/by-uuid/0f3a7c2e-igloo-root";
          iceberg-configuration = false;
          iceberg-hardware = false;
          iceberg-root = "/dev/null";
        };
      }
    );

    test-smallest-den-builds = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo.nixos.imports = [ configuration ];
        expr = lib.hasSuffix "-nixos-system-igloo-${igloo.system.nixos.label}.drv" igloo.system.build.toplevel.drvPath;
        expected = true;
      }
    );

    # "Den's first helpers": the batteries agree with what configuration.nix already sets.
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

    # A Den host named differently from configuration.nix's hostName conflicts with the battery.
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

    # "Home Manager and your user".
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

    # "A second host and a standalone home": one den.users entry, one host override, one home.
    test-second-host-and-home = denTest (
      { den, config, ... }:
      let
        editorOn =
          cfg:
          builtins.head (
            builtins.filter (n: n == "vim" || n == "helix") (map (p: p.pname or "") cfg.home.packages)
          );
        hmOf = host: config.flake.nixosConfigurations.${host}.config.home-manager.users.tux;
      in
      {
        den.users.tux.editor = lib.mkDefault "vim";
        den.hosts.x86_64-linux = {
          igloo.users.tux = { };
          iceberg.users.tux.editor = "helix";
        };
        den.homes.x86_64-linux.tux = { };
        den.default.includes = [ den.batteries.hostname ];
        den.aspects.igloo.nixos.imports = [ configuration ];
        den.aspects.iceberg.nixos = bootable;
        den.aspects.tux.includes = [
          den.batteries.define-user
          den.batteries.primary-user
          (
            { user, ... }:
            {
              homeManager =
                { pkgs, ... }:
                {
                  home.packages = [ pkgs.${user.editor} ];
                };
            }
          )
        ];
        expr = {
          igloo = editorOn (hmOf "igloo");
          iceberg = editorOn (hmOf "iceberg");
          home = editorOn config.flake.homeConfigurations.tux.config;
          iceberg-host = config.flake.nixosConfigurations.iceberg.config.networking.hostName;
        };
        expected = {
          igloo = "vim";
          iceberg = "helix";
          home = "vim";
          iceberg-host = "iceberg";
        };
      }
    );

    test-second-host-plain-both-conflicts = denTest (
      { den, ... }:
      {
        den.users.tux.editor = "vim";
        den.hosts.x86_64-linux.iceberg.users.tux.editor = "helix";
        expr = den.hosts.x86_64-linux.iceberg.users.tux.editor;
        expectedError = conflict;
      }
    );
  };
}
