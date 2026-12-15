# Backs the "New project" tab of docs/src/content/docs/tutorials/minimal.mdx.
# It runs the minimal template's own modules, which `nix flake init` copies.
{ inputs, lib, ... }:
let
  igloo =
    extra:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        ../../../minimal/modules/den.nix
        ../../../minimal/modules/nh.nix
      ]
      ++ extra;
    }).config.flake.nixosConfigurations.igloo.config;

  # "Check it": the groups tux ends up in, in the order the page prints them.
  groups = cfg: cfg.users.users.tux.extraGroups;
in
{
  flake.tests.docs-installation-new-project = {
    test-check-it = {
      expr = groups (igloo [ ]);
      expected = [
        "audio"
        "wheel"
        "networkmanager"
      ];
    };

    # The page says Nix warns about system.stateVersion: the template leaves it
    # unset, so NixOS falls back to its default.
    test-state-version-unset = {
      expr = (igloo [ ]).system.stateVersion == lib.trivial.release;
      expected = true;
    };

    # "Build it" builds this derivation.
    test-build-it = {
      expr = lib.isDerivation (igloo [ ]).system.build.toplevel;
      expected = true;
    };
  };
}
