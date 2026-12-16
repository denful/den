{ inputs, lib, ... }:
let
  lock = builtins.fromJSON (builtins.readFile ../../templates/ci/flake.lock);
  locked = lock.nodes.nix-effects.locked;
  nix-effects = import ./pinned-fetch.nix locked;
  nfx = import nix-effects { inherit lib; };
in
inputs.nix-effects.lib or nfx
