# The examples in docs/src/content/docs/guides/user-registry.mdx and the
# `den.users` entries of reference/schema.mdx.
{ denTest, lib, ... }:
let
  h = "x86_64-linux";
  usersOf = den: host: den.hosts.${h}.${host}.users;
  tux = den: host: (usersOf den host).tux;
  # Enough of a NixOS host to build its config.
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
  # One row of the guide's priority table: the registry's and a host's `shell`.
  row =
    reg: host: outcome:
    denTest (
      { den, ... }:
      {
        den.users.tux.shell = reg;
        den.hosts.${h}.igloo.users.tux = lib.optionalAttrs (host != null) { shell = host; };
        expr = (tux den "igloo").shell;
      }
      // outcome
    );
in
{
  flake.tests.docs-user-registry = {

    test-declare = denTest (
      { den, ... }:
      {
        den.users.tux = {
          shell = lib.mkDefault "zsh";
          groups = [ "wheel" ];
        };
        den.hosts.x86_64-linux = {
          igloo.users.tux = { };
          iceberg.users.tux = {
            shell = "fish";
            groups = [ "video" ];
          };
        };
        expr = {
          igloo = {
            inherit (tux den "igloo") shell groups;
          };
          iceberg = {
            inherit (tux den "iceberg") shell;
            groups = lib.sort lib.lessThan (tux den "iceberg").groups;
          };
          registry = den.users.tux.shell;
        };
        expected = {
          igloo = {
            shell = "zsh";
            groups = [ "wheel" ];
          };
          iceberg = {
            shell = "fish";
            groups = [
              "video"
              "wheel"
            ];
          };
          registry = "zsh";
        };
      }
    );

    test-function-entry = denTest (
      { den, ... }:
      {
        den.users.tux =
          { host, ... }:
          {
            motd = "Welcome to ${host.name}";
          };
        den.hosts.${h}.igloo.users.tux = { };
        expr = (tux den "igloo").motd;
        expected = "Welcome to igloo";
      }
    );

    test-row-default-alone = row (lib.mkDefault "zsh") null { expected = "zsh"; };
    test-row-default-host-plain = row (lib.mkDefault "zsh") "fish" { expected = "fish"; };
    test-row-plain-both = row "zsh" "fish" { expectedError = conflict; };
    test-row-force = row (lib.mkForce "zsh") "fish" { expected = "zsh"; };
    test-row-equal = row "zsh" "zsh" { expected = "zsh"; };

    # A whole-entry mkDefault loses as a whole to a plain `{ }` listing.
    test-whole-entry-default-dropped = denTest (
      { den, ... }:
      {
        den.users.tux = lib.mkDefault { shell = "zsh"; };
        den.hosts.${h}.igloo.users.tux = { };
        expr = (tux den "igloo") ? shell;
        expected = false;
      }
    );

    test-computed-host-users = denTest (
      { den, ... }:
      {
        den.users.tux.groups = [ "wheel" ];
        den.users.pingu.groups = [ "video" ];
        den.hosts.x86_64-linux.igloo.users = lib.mapAttrs (_: _: { }) (
          lib.filterAttrs (_: user: lib.elem "wheel" (user.groups or [ ])) den.users
        );
        den.hosts.x86_64-linux.iceberg.users.alice = { };
        expr = {
          igloo = builtins.attrNames (usersOf den "igloo");
          igloo-groups = (tux den "igloo").groups;
          registry = builtins.attrNames den.users;
        };
        expected = {
          igloo = [ "tux" ];
          igloo-groups = [ "wheel" ];
          registry = [
            "pingu"
            "tux"
          ];
        };
      }
    );

    # A user listed on a host that has no entry for it is the host's alone.
    test-unregistered-host-user = denTest (
      { den, ... }:
      {
        den.users.tux.shell = "zsh";
        den.hosts.x86_64-linux.igloo.users = {
          alice = { };
          tux = { };
        };
        expr = {
          registry = builtins.attrNames den.users;
          igloo = builtins.attrNames (usersOf den "igloo");
        };
        expected = {
          registry = [ "tux" ];
          igloo = [
            "alice"
            "tux"
          ];
        };
      }
    );

    # A host listing a user named after a declared option fails every host's build.
    test-declared-option-collision-stops-other-host = denTest (
      { config, ... }:
      {
        options.den.users.registry = lib.mkOption {
          type = lib.types.attrsOf lib.types.raw;
          default = { };
        };
        config = {
          den.aspects.igloo.nixos = bootable;
          den.aspects.bad.nixos = bootable;
          den.hosts.x86_64-linux = {
            igloo.users.tux = { };
            bad.users.registry = { };
          };
          expr = config.flake.nixosConfigurations.igloo.config.networking.hostName;
          expectedError = {
            type = "ThrownError";
            msg = "den.users.registry is a declared option, not a user";
          };
        };
      }
    );
  };
}
