let
  sources = import ./npins;
  with-inputs = import sources.with-inputs sources {
    # Uncomment for local checkout on CI.
    # Do NOT commit this line uncommented, or it will break the template for new users.
    # den.outPath = ./../..;
  };

  mkOutputs =
    inputs:
    let
      # Den collects every output under its `flake` option (the flake-parts convention).
      outputs =
        (inputs.nixpkgs.lib.evalModules {
          modules = [ (inputs.import-tree ./modules) ];
          specialArgs = {
            inherit inputs;
            inherit (inputs) self;
          };
        }).config.flake;
    in
    outputs;

in
with-inputs mkOutputs
