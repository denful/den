# Regression: hosts on different systems sharing one intoAttr are told apart
# by @system, but two distinct hosts on the SAME system in that group both
# became shared@x86_64-linux, and lib.recursiveUpdate grafted one host's
# configuration onto the other with no warning. Distinct entities colliding on
# one name@system are now refused; a repeat of the same entity is still kept.
{ denTest, lib, ... }:
let
  shared = [
    "nixosConfigurations"
    "shared"
  ];
  names = attrs: builtins.sort (a: b: a < b) (builtins.attrNames attrs);
  throws = msg: {
    expectedError = {
      type = "ThrownError";
      inherit msg;
    };
  };
in
{
  flake.tests.intoattr-mixed-system-collision = {

    # The reported case: igloo and iceberg on x86_64-linux, penguin on
    # aarch64-linux, all publishing nixosConfigurations.shared.
    test-distinct-hosts-same-system-refused = denTest (
      { config, ... }:
      {
        den.hosts.x86_64-linux.igloo.intoAttr = shared;
        den.hosts.x86_64-linux.iceberg.intoAttr = shared;
        den.hosts.aarch64-linux.penguin.intoAttr = shared;
        expr = names config.flake.nixosConfigurations;
      }
      // throws "den: hosts `iceberg` and `igloo` both publish flake\\.nixosConfigurations\\.shared@x86_64-linux.*give all but one of them their own intoAttr"
    );

    # Different systems only: each name is qualified with @system.
    test-one-host-per-system-qualified = denTest (
      { config, ... }:
      {
        den.hosts.x86_64-linux.igloo.intoAttr = shared;
        den.hosts.aarch64-linux.penguin.intoAttr = shared;
        expr = names config.flake.nixosConfigurations;
        expected = [
          "shared@aarch64-linux"
          "shared@x86_64-linux"
        ];
      }
    );

    # Documented single-system behaviour is unchanged: Den warns and keeps the last.
    test-single-system-keeps-last = denTest (
      { config, ... }:
      {
        den.hosts.x86_64-linux.igloo.intoAttr = shared;
        den.hosts.x86_64-linux.iceberg.intoAttr = shared;
        expr = names config.flake.nixosConfigurations;
        expected = [ "shared" ];
      }
    );

    # The same host instantiated by two policies in a mixed-system group is a
    # repeat, not a collision: both systems still publish.
    test-same-host-repeated-kept = denTest (
      { config, den, ... }:
      {
        den.hosts.x86_64-linux.igloo.intoAttr = shared;
        den.hosts.aarch64-linux.penguin.intoAttr = shared;
        den.policies.instantiate-igloo-again =
          { system, ... }:
          lib.optional (system == "x86_64-linux") (den.lib.policy.instantiate den.hosts.x86_64-linux.igloo);
        den.schema.flake-system.includes = [ den.policies.instantiate-igloo-again ];
        expr = {
          published = names config.flake.nixosConfigurations;
          system = config.flake.nixosConfigurations."shared@x86_64-linux".config.nixpkgs.hostPlatform.system;
        };
        expected = {
          published = [
            "shared@aarch64-linux"
            "shared@x86_64-linux"
          ];
          system = "x86_64-linux";
        };
      }
    );
  };
}
