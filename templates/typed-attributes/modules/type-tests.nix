# A nix-unit test that a wrong value is refused. Run it with
#   nix run github:nix-community/nix-unit -- --flake .#tests
# It evaluates this fleet again with one bad servicePorts value added.
{ inputs, lib, ... }:
{
  flake.tests.servicePorts.test-rejects-a-string-port = {
    expr =
      (lib.evalModules {
        specialArgs = { inherit inputs; };
        modules = [
          (inputs.import-tree ./.)
          {
            den.aspects.iceberg.servicePorts = {
              service = "ntp";
              port = "123";
            };
          }
        ];
      }).config.flake.nixosConfigurations.iceberg.config.networking.hostName;
    expectedError = {
      type = "ThrownError";
      msg = "den\\.attributes\\.servicePorts\\..*\\.port' is not of type";
    };
  };
}
