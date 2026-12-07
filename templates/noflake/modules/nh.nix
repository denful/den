# Provides shell utilities under `den.sh` for building OS configurations using
# github:nix-community/nh instead of nixos-rebuild, etc
{
  lib,
  den,
  inputs,
  ...
}:
{
  # Under `flake`, because default.nix returns `.config.flake`.
  options.flake.den.sh = lib.mkOption {
    description = "Non-flake Den shell environment";
    default = den.lib.nh.denShell { fromFlake = false; } (import inputs.nixpkgs { });
  };
}
