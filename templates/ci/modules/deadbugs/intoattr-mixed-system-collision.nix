# Regression: hosts on different systems sharing one intoAttr are told apart
# by @system, but two distinct hosts on the SAME system in that group both
# became shared@x86_64-linux, and lib.recursiveUpdate grafted one host's
# configuration onto the other with no warning. Den now checks each final
# output path once: distinct entities meeting there are refused, whether the
# name was generated or set by hand; a repeat of one entity is still kept.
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
      // throws "den: host `iceberg` and host `igloo` publish the same output flake\\.nixosConfigurations\\.shared@x86_64-linux, so their configurations would be merged; give all but one of them their own intoAttr"
    );

    # Three hosts on one system are all named.
    test-three-hosts-named = denTest (
      { config, ... }:
      {
        den.hosts.x86_64-linux.igloo.intoAttr = shared;
        den.hosts.x86_64-linux.iceberg.intoAttr = shared;
        den.hosts.x86_64-linux.glacier.intoAttr = shared;
        den.hosts.aarch64-linux.penguin.intoAttr = shared;
        expr = names config.flake.nixosConfigurations;
      }
      // throws "den: host `glacier`, host `iceberg` and host `igloo` publish the same output flake\\.nixosConfigurations\\.shared@x86_64-linux"
    );

    # Homes are refused the same way.
    test-distinct-homes-same-system-refused = denTest (
      { config, den, ... }:
      {
        den.homes.x86_64-linux.tux.intoAttr = [
          "homeConfigurations"
          "shared"
        ];
        den.homes.x86_64-linux.pingu.intoAttr = [
          "homeConfigurations"
          "shared"
        ];
        den.homes.aarch64-linux.tux.intoAttr = [
          "homeConfigurations"
          "shared"
        ];
        den.default.homeManager.home.stateVersion = "25.11";
        den.default.includes = [ den.provides.define-user ];
        expr = names config.flake.homeConfigurations;
      }
      // throws "den: home `pingu` and home `tux` publish the same output flake\\.homeConfigurations\\.shared@x86_64-linux"
    );

    # A name set by hand that matches a generated name@system is the same graft.
    test-explicit-name-meets-qualified-refused = denTest (
      { config, ... }:
      {
        den.hosts.x86_64-linux.igloo.intoAttr = shared;
        den.hosts.aarch64-linux.penguin.intoAttr = shared;
        den.hosts.x86_64-linux.iceberg.intoAttr = [
          "nixosConfigurations"
          "shared@x86_64-linux"
        ];
        expr = names config.flake.nixosConfigurations;
      }
      // throws "den: host `iceberg` and host `igloo` publish the same output flake\\.nixosConfigurations\\.shared@x86_64-linux"
    );

    # That name on its own is fine.
    test-explicit-name-alone-published = denTest (
      { config, ... }:
      {
        den.hosts.x86_64-linux.iceberg.intoAttr = [
          "nixosConfigurations"
          "shared@x86_64-linux"
        ];
        expr = names config.flake.nixosConfigurations;
        expected = [ "shared@x86_64-linux" ];
      }
    );

    # Paths that read the same when dotted are still different outputs.
    test-dotted-segments-kept-apart = denTest (
      { config, ... }:
      {
        den.hosts.x86_64-linux.igloo.intoAttr = [
          "nixosConfigurations"
          "web.prod"
        ];
        den.hosts.x86_64-linux.iceberg.intoAttr = [
          "nixosConfigurations"
          "web"
          "prod"
        ];
        expr = {
          top = names config.flake.nixosConfigurations;
          nested = names config.flake.nixosConfigurations.web;
        };
        expected = {
          top = [
            "web"
            "web.prod"
          ];
          nested = [ "prod" ];
        };
      }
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
        den.aspects.igloo.nixos.networking.hostName = "igloo";
        den.aspects.iceberg.nixos.networking.hostName = "iceberg";
        expr = {
          published = names config.flake.nixosConfigurations;
          kept = config.flake.nixosConfigurations.shared.config.networking.hostName;
        };
        expected = {
          published = [ "shared" ];
          kept = "igloo";
        };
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

    # A repeated host is published once, not merged: two extra requests for
    # igloo give outputs with different attributes, and a merge would carry both.
    test-same-host-repeated-published-once = denTest (
      { config, den, ... }:
      let
        igloo = den.hosts.x86_64-linux.igloo;
      in
      {
        den.hosts.x86_64-linux.igloo.intoAttr = shared;
        den.hosts.aarch64-linux.penguin.intoAttr = shared;
        den.policies.instantiate-igloo-copies =
          { system, ... }:
          lib.optionals (system == "x86_64-linux") [
            (den.lib.policy.instantiate (igloo // { instantiate = _: { fromA = true; }; }))
            (den.lib.policy.instantiate (igloo // { instantiate = _: { fromB = true; }; }))
          ];
        den.schema.flake-system.includes = [ den.policies.instantiate-igloo-copies ];
        expr =
          builtins.length (
            builtins.filter (
              n:
              builtins.elem n [
                "fromA"
                "fromB"
              ]
            ) (builtins.attrNames config.flake.nixosConfigurations."shared@x86_64-linux")
          ) <= 1;
        expected = true;
      }
    );

    # Custom specs with no entity identity are left as they were: two of them
    # on one system beside a host on another still both reach the output.
    test-custom-specs-unchanged = denTest (
      { config, den, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.hosts.aarch64-linux.penguin.intoAttr = shared;
        den.policies.custom-shared =
          { system, ... }:
          lib.optionals (system == "x86_64-linux") [
            (den.lib.policy.instantiate {
              name = "custom-a";
              class = "nixos";
              system = "x86_64-linux";
              intoAttr = shared;
              instantiate = _: { fromA = true; };
            })
            (den.lib.policy.instantiate {
              name = "custom-b";
              class = "nixos";
              system = "x86_64-linux";
              intoAttr = shared;
              instantiate = _: { fromB = true; };
            })
          ];
        den.schema.flake-system.includes = [ den.policies.custom-shared ];
        expr = config.flake.nixosConfigurations."shared@x86_64-linux";
        expected = {
          fromA = true;
          fromB = true;
        };
      }
    );
  };
}
